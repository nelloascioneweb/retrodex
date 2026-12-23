package io.github.nelloascioneweb.retrodex.engine

import android.content.ContentResolver
import android.graphics.Bitmap
import android.net.Uri
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.RandomAccessFile
import java.util.zip.CRC32

/**
 * GBA, GB/GBC and DS games (ROM files run by the handheld emulators).
 *
 * A handheld game is a folder in the games directory holding one ROM file
 * ("game.gba", "game.nds"…) and retrodex.json with "system" set. The ROM
 * comes from the player (raw or inside a zip): Retrodex never ships one.
 * A ROM hack patch (IPS/UPS/BPS/xdelta) is applied in place, after checking
 * that the ROM is the one the patch was made for.
 */
object Handheld {
  /** File extension -> system id. */
  val romSystems = mapOf("gba" to "gba", "gb" to "gb", "gbc" to "gbc", "sgb" to "gb", "nds" to "nds")
  val patchExtensions = setOf("ips", "ups", "bps", "xdelta", "xdelta3", "vcdiff")

  /** Cartridge saves from other emulators (raw SRAM; .dsv has a DeSmuME footer). */
  val saveExtensions = setOf("sav", "srm", "dsv", "sa1")
  const val MAX_SAVE_BYTES = 16 * 1024 * 1024

  private val DESMUME_MARKER = "|<--Snip above here to create a raw sav by excluding this DeSmuME savedata footer:".toByteArray()

  /** Reads up to [limit] bytes (fewer at the end of the stream). */
  fun readAtMost(input: java.io.InputStream, limit: Int): ByteArray {
    val out = java.io.ByteArrayOutputStream()
    val buf = ByteArray(minOf(64 * 1024, maxOf(limit, 1)))
    while (out.size() < limit) {
      val n = input.read(buf, 0, minOf(buf.size, limit - out.size()))
      if (n < 0) break
      out.write(buf, 0, n)
    }
    return out.toByteArray()
  }

  /** Drops the footer DeSmuME (and DraStic) append to .dsv saves. */
  fun stripDesmumeFooter(data: ByteArray): ByteArray {
    val m = DESMUME_MARKER
    for (i in data.size - m.size downTo maxOf(0, data.size - 256)) {
      var match = true
      for (j in m.indices) if (data[i + j] != m[j]) { match = false; break }
      if (match) return data.copyOf(i)
    }
    return data
  }

  fun systemOf(name: String): String? = romSystems[name.substringAfterLast('.', "").lowercase()]
  fun isPatchName(name: String) = name.substringAfterLast('.', "").lowercase() in patchExtensions
  fun isRomSystem(system: String?) = system != null && system in romSystems.values

  /** Entries to ignore in zips made on a Mac. */
  fun isJunk(name: String) = name.startsWith("__MACOSX/") || name.substringAfterLast('/').startsWith("._")

  /** The ROM inside a zip (the largest, if several). */
  fun romEntry(names: List<Pair<String, Long>>): Pair<String, Long>? =
    names.filter { !isJunk(it.first) && systemOf(it.first) != null }.maxByOrNull { it.second }

  /** The patch inside a zip (the largest, if several). */
  fun patchEntry(names: List<Pair<String, Long>>): Pair<String, Long>? =
    names.filter { !isJunk(it.first) && isPatchName(it.first) }.maxByOrNull { it.second }

  /** True when the stream starts like a zip ("PK"). */
  fun looksLikeZip(head: ByteArray) = head.size >= 2 && head[0] == 'P'.code.toByte() && head[1] == 'K'.code.toByte()

  fun readHead(resolver: ContentResolver, uri: Uri, n: Int = 0x200): ByteArray =
    (resolver.openInputStream(uri) ?: throw IOException("Cannot open the file")).use { input ->
      val buf = ByteArray(n)
      var off = 0
      while (off < n) {
        val r = input.read(buf, off, n - off)
        if (r < 0) break
        off += r
      }
      buf.copyOf(off)
    }

  /** Opens [uri] (raw file, or the entry [entry] of a zip) and runs [block] on the stream. */
  fun <T> openSource(resolver: ContentResolver, uri: Uri, entry: String?, block: (InputStream) -> T): T {
    if (entry == null) {
      val raw = resolver.openInputStream(uri) ?: throw IOException("Cannot open the file")
      return raw.buffered(1024 * 1024).use(block)
    }
    // Other entries may have non-UTF-8 names (old Windows zips): then read
    // the zip again with a charset that accepts any byte.
    for (charset in listOf(Charsets.UTF_8, Charsets.ISO_8859_1)) {
      val raw = resolver.openInputStream(uri) ?: throw IOException("Cannot open the file")
      try {
        ZipInputStream(raw.buffered(1024 * 1024), charset).use { zip ->
          while (true) {
            val e = zip.nextEntry ?: break
            if (!e.isDirectory && strictEntryName(e, charset).replace('\\', '/') == entry) return block(zip)
          }
        }
        break
      } catch (e: IllegalArgumentException) {
        continue
      } finally {
        raw.close()
      }
    }
    throw IOException("$entry not found in the archive")
  }

  /** Copies a stream to [dest], reporting the bytes written. Returns the CRC32. */
  fun copy(input: InputStream, dest: File, onProgress: (Long) -> Unit): Long {
    val crc = CRC32()
    dest.parentFile?.mkdirs()
    dest.outputStream().use { out ->
      val buffer = ByteArray(1024 * 1024)
      var done = 0L
      var last = 0L
      while (true) {
        val n = input.read(buffer)
        if (n < 0) break
        out.write(buffer, 0, n)
        crc.update(buffer, 0, n)
        done += n
        if (done - last > 4L * 1024 * 1024) {
          last = done
          onProgress(done)
        }
      }
      onProgress(done)
    }
    return crc.value
  }

  /** Checks the header of a ROM file; null when it is not a ROM of [system]. */
  fun checkHeader(rom: File, system: String): RomHeader? {
    RandomAccessFile(rom, "r").use { f ->
      val h = ByteArray(0x200)
      f.readFully(h, 0, minOf(0x200, f.length().toInt()))
      return when (system) {
        // Fixed value 0x96 at 0xB2 in every GBA cartridge header.
        "gba" -> if ((h[0xB2].toInt() and 0xff) == 0x96) RomHeader(ascii(h, 0xA0, 12), ascii(h, 0xAC, 4)) else null
        // Start of the Nintendo logo at 0x104.
        "gb", "gbc" -> if ((h[0x104].toInt() and 0xff) == 0xCE && (h[0x105].toInt() and 0xff) == 0xED)
          RomHeader(ascii(h, 0x134, 11), ascii(h, 0x13F, 4)) else null
        // CRC16 of the Nintendo logo, always 0xCF56, at 0x15C.
        "nds" -> if ((h[0x15C].toInt() and 0xff) == 0x56 && (h[0x15D].toInt() and 0xff) == 0xCF)
          RomHeader(ascii(h, 0, 12), ascii(h, 0x0C, 4)) else null
        else -> null
      }
    }
  }

  /**
   * A DS ROM as it is on the cartridge, with its first 2 KB (secure area)
   * encrypted: it plays, but patches are made for the usual decrypted copies.
   */
  fun isEncrypted(rom: File, system: String): Boolean = system == "nds" && RandomAccessFile(rom, "r").use { f ->
    if (f.length() < 0x8000) return false
    // Only programs that start at 0x4000 have a secure area.
    if (hex(f, 0x20, 4) != "00400000") return false
    val start = hex(f, 0x4000, 8)
    start != "ffdeffe7ffdeffe7" && start != "0000000000000000"
  }

  private fun hex(f: RandomAccessFile, at: Long, n: Int): String {
    val b = ByteArray(n)
    f.seek(at)
    f.readFully(b)
    return b.joinToString("") { "%02x".format(it) }
  }

  data class RomHeader(val title: String, val code: String)

  private fun ascii(h: ByteArray, at: Int, n: Int) =
    String(h, at, n, Charsets.ISO_8859_1).trimEnd('\u0000', ' ').filter { it.code in 32..126 }

  /**
   * The 32x32 icon of a DS game (banner), scaled up 4 times without blurring,
   * written as PNG. Returns false when the ROM has no banner.
   */
  fun writeNdsIcon(rom: File, dest: File): Boolean {
    RandomAccessFile(rom, "r").use { f ->
      f.seek(0x68)
      val b = ByteArray(4)
      f.readFully(b)
      val offset = (b[0].toLong() and 0xff) or ((b[1].toLong() and 0xff) shl 8) or
        ((b[2].toLong() and 0xff) shl 16) or ((b[3].toLong() and 0xff) shl 24)
      if (offset <= 0 || offset + 0x240 > f.length()) return false
      val banner = ByteArray(0x240)
      f.seek(offset)
      f.readFully(banner)
      val palette = IntArray(16) { i ->
        val c = (banner[0x220 + i * 2].toInt() and 0xff) or ((banner[0x221 + i * 2].toInt() and 0xff) shl 8)
        val r = (c and 31) * 255 / 31
        val g = ((c shr 5) and 31) * 255 / 31
        val bl = ((c shr 10) and 31) * 255 / 31
        if (i == 0) 0 else (0xff shl 24) or (r shl 16) or (g shl 8) or bl
      }
      val scale = 4
      val pixels = IntArray(32 * scale * 32 * scale)
      // 4 bits per pixel, in 8x8 tiles, 4x4 tiles.
      for (tile in 0 until 16) {
        for (i in 0 until 32) {
          val byte = banner[0x20 + tile * 32 + i].toInt() and 0xff
          for (half in 0 until 2) {
            val color = palette[(byte shr (half * 4)) and 15]
            val px = (tile % 4) * 8 + (i % 4) * 2 + half
            val py = (tile / 4) * 8 + i / 4
            for (dy in 0 until scale) for (dx in 0 until scale) {
              pixels[(py * scale + dy) * 32 * scale + px * scale + dx] = color
            }
          }
        }
      }
      if (pixels.all { it == 0 }) return false
      val bmp = Bitmap.createBitmap(pixels, 32 * scale, 32 * scale, Bitmap.Config.ARGB_8888)
      dest.parentFile?.mkdirs()
      dest.outputStream().use { bmp.compress(Bitmap.CompressFormat.PNG, 100, it) }
      bmp.recycle()
      return true
    }
  }

  /** "v1.0.9", "4.0.3b", "patch 2". A number on its own stays: it can be the game's ("Black 2"). */
  private val versions = Regex(
    "(?<![a-z0-9])((v\\d+([._]\\d+)*|\\d+(\\.\\d+)+)[a-z]?|(patch|rev|beta|alpha|rc)[\\s_-]+\\d+)(?![a-z0-9])",
    RegexOption.IGNORE_CASE
  )

  private val noise = Regex(
    "^(rc\\d*|beta\\d*|alpha\\d*|official|patch(ed)?|final|full|" +
      "en|eng|english|it|ita|es|esp|fr|fre|de|ger|jp|jpn|usa|eur|europe|u|e|j|rom|hack|romhack|version|ver)$",
    RegexOption.IGNORE_CASE
  )

  /**
   * A readable title from a file name: "Pokemon Unbound Official.ups" ->
   * "Pokemon Unbound", "boundless-black-2-v1.0.9.xdelta" -> "Boundless black 2".
   * Tags in brackets ("(U)", "[a1]") and version numbers are dropped.
   */
  fun titleFromName(fileName: String): String {
    val base = fileName.substringAfterLast('/').substringBeforeLast('.')
      .replace(Regex("[\\[(][^\\])]*[\\])]"), " ")
      .replace(Regex("^\\d{3,5}\\s*-\\s*"), "") // "1636 - " numbering of ROM sets
      .replace(versions, " ")
    val words = base.split(Regex("[\\s_\\-.]+")).filter { it.isNotEmpty() }
    val kept = words.filterNot { noise.matches(it) }.ifEmpty { words }
    val title = kept.joinToString(" ").trim()
    return if (title == title.lowercase()) title.replaceFirstChar { it.uppercase() } else title
  }

  /** Kind of patch from its first bytes, or null. */
  fun patchFormat(head: ByteArray): RomPatch.Format? = RomPatch.detect(head)
}
