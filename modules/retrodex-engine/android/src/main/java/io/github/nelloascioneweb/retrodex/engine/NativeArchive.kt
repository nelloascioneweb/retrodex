package io.github.nelloascioneweb.retrodex.engine

import android.os.ParcelFileDescriptor
import java.io.File
import java.io.IOException
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

/**
 * .rar (RAR4, RAR5) and .7z archives, read by librdxarchive (libarchive,
 * BSD-2-Clause, built by .github/workflows/emulators.yml). The import turns
 * them into a plain zip in the cache, so everything after reads a zip. The same
 * library reads the installers (.exe) made with Inno Setup, without running them.
 */
internal object NativeArchive {
  private val loaded: Boolean = try {
    System.loadLibrary("rdxarchive")
    true
  } catch (e: UnsatisfiedLinkError) {
    false
  }

  @JvmStatic private external fun open(fd: Int): Long
  @JvmStatic private external fun next(handle: Long, info: LongArray): ByteArray?
  @JvmStatic private external fun read(handle: Long, buf: ByteArray, off: Int, len: Int): Int
  @JvmStatic private external fun position(handle: Long): Long
  @JvmStatic private external fun close(handle: Long)

  private val RAR = byteArrayOf(0x52, 0x61, 0x72, 0x21, 0x1A, 0x07)
  private val SEVEN_ZIP = byteArrayOf(0x37, 0x7A, 0xBC.toByte(), 0xAF.toByte(), 0x27, 0x1C)

  /** How many bytes [kindOf] needs. */
  const val HEAD = 4096

  /** "rar", "7z", "exe" (a Windows program) or null, from the first bytes of a file. */
  fun kindOf(head: ByteArray): String? = when {
    startsWith(head, RAR) -> "rar"
    startsWith(head, SEVEN_ZIP) -> "7z"
    isProgram(head) -> "exe"
    else -> null
  }

  private fun startsWith(head: ByteArray, magic: ByteArray) =
    head.size >= magic.size && magic.indices.all { head[it] == magic[it] }

  /** "MZ", and "PE" where the header says. */
  private fun isProgram(head: ByteArray): Boolean {
    if (head.size < 64 || head[0] != 0x4D.toByte() || head[1] != 0x5A.toByte()) return false
    val at = (0..3).sumOf { (head[60 + it].toLong() and 0xFF) shl (8 * it) }
    return at + 4 <= head.size && startsWith(head.copyOfRange(at.toInt(), at.toInt() + 4), byteArrayOf(0x50, 0x45, 0, 0))
  }

  /** The archive has a password: Retrodex can't open it. */
  class Encrypted(message: String) : IOException(message)

  /**
   * Writes every file of the archive open in [pfd] to [dest] as a zip
   * (stored, UTF-8 names). [progress] gets the archive bytes read so far.
   */
  fun toZip(pfd: ParcelFileDescriptor, dest: File, progress: (Long) -> Unit) {
    if (!loaded) throw IOException("librdxarchive is missing")
    val handle = open(pfd.fd)
    if (handle == 0L) throw IOException("Out of memory")
    try {
      ZipOutputStream(dest.outputStream().buffered(1024 * 1024)).use { zip ->
        zip.setLevel(0)
        val info = LongArray(3)
        val buffer = ByteArray(1024 * 1024)
        val seen = HashSet<String>()
        var last = 0L
        while (true) {
          val raw = try {
            next(handle, info) ?: break
          } catch (e: IOException) {
            if (e.message?.contains("ncrypt") == true) throw Encrypted(e.message!!)
            throw e
          }
          val name = String(raw, Charsets.UTF_8).replace('\\', '/').trimStart('/')
          if (info[2] != 0L) throw Encrypted("$name is encrypted")
          if (info[1] != 0L || name.isEmpty() || name.endsWith("/")) continue
          if (!seen.add(name)) continue
          // Stored entries need their size and CRC up front: the file is
          // written with DEFLATED at level 0 instead, which streams.
          val entry = ZipEntry(name).apply { method = ZipEntry.DEFLATED }
          zip.putNextEntry(entry)
          while (true) {
            val n = try {
              read(handle, buffer, 0, buffer.size)
            } catch (e: IOException) {
              if (e.message?.contains("ncrypt") == true) throw Encrypted(e.message!!)
              // Which file and where, for the error report.
              throw IOException("${e.message} (in $name at ${position(handle)})", e)
            }
            if (n <= 0) break
            zip.write(buffer, 0, n)
            val pos = position(handle)
            if (pos - last > 4L * 1024 * 1024) {
              last = pos
              progress(pos)
            }
          }
          zip.closeEntry()
        }
      }
    } catch (e: Exception) {
      dest.delete()
      throw e
    } finally {
      close(handle)
    }
  }
}
