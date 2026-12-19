package io.github.nelloascioneweb.retrodex.engine

import org.apache.commons.compress.archivers.zip.ZipArchiveEntry
import org.apache.commons.compress.archivers.zip.ZipArchiveInputStream
import java.io.Closeable
import java.io.File
import java.io.FilterInputStream
import java.io.IOException
import java.io.InputStream
import java.nio.ByteBuffer
import java.nio.channels.SeekableByteChannel
import java.nio.charset.CharacterCodingException
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction
import java.util.Enumeration
import java.util.zip.ZipEntry
import org.apache.commons.compress.archivers.zip.ZipFile as CommonsZipFile
import org.tukaani.xz.LZMAInputStream
import org.tukaani.xz.XZInputStream

/*
 * Zip reading through Apache Commons Compress instead of java.util.zip, with
 * the same shape as the java.util.zip classes the import code uses. Android's
 * own reader only knows Stored and Deflate: zips made by Windows Explorer for
 * files over 2 GB (Deflate64) or by 7-Zip (BZip2, LZMA) failed with
 * "invalid compression method".
 */

/** Stream reader, like java.util.zip.ZipInputStream. */
internal class ZipInputStream(input: InputStream, charset: Charset) :
  FilterInputStream(ZipArchiveInputStream(input, charset.name(), true, true, true)) {
  private val zip get() = `in` as ZipArchiveInputStream

  /** The next entry, positioned so that read() returns its data. */
  val nextEntry: ZipArchiveEntry?
    get() = zip.nextZipEntry
}

/** Random-access reader, like java.util.zip.ZipFile. */
internal class ZipFile private constructor(private val zf: CommonsZipFile) : Closeable {
  constructor(file: File, charset: Charset) : this(CommonsZipFile(file, charset.name()))

  /** Reads through [channel], which it closes when closed. */
  constructor(channel: SeekableByteChannel, charset: Charset) :
    this(CommonsZipFile(channel, "picked file", charset.name(), true))

  fun entries(): Enumeration<ZipArchiveEntry> = zf.entries

  fun getInputStream(entry: ZipEntry): InputStream {
    val e = entry as ZipArchiveEntry
    return when (e.method) {
      LZMA_METHOD -> lzmaStream(zf.getRawInputStream(e).buffered(), e.size)
      XZ_METHOD -> XZInputStream(zf.getRawInputStream(e).buffered())
      else -> zf.getInputStream(e)
    }
  }

  private companion object {
    // Methods Commons Compress lists but only reads in ZipArchiveInputStream
    // (not at all, here): decoded with the xz library instead.
    const val LZMA_METHOD = 14
    const val XZ_METHOD = 95

    /**
     * Zip LZMA data (APPNOTE 5.8.8): version (2 bytes), properties size
     * (2 bytes, little-endian, 5), properties (lc/lp/pb byte + dictionary
     * size), then the raw LZMA stream, with or without an end marker.
     */
    fun lzmaStream(raw: InputStream, size: Long): InputStream {
      val head = ByteArray(4)
      readFully(raw, head)
      val propsSize = (head[2].toInt() and 0xFF) or ((head[3].toInt() and 0xFF) shl 8)
      if (propsSize < 5) throw IOException("Bad LZMA properties size $propsSize")
      val props = ByteArray(propsSize)
      readFully(raw, props)
      val dict = (props[1].toInt() and 0xFF) or ((props[2].toInt() and 0xFF) shl 8) or
        ((props[3].toInt() and 0xFF) shl 16) or ((props[4].toInt() and 0xFF) shl 24)
      // Decoded as "ends with an end marker" (the marker is optional in zips)
      // and cut at the size in the central directory, so both kinds work.
      val lzma = LZMAInputStream(raw, -1L, props[0], dict)
      return if (size >= 0) Limited(lzma, size) else lzma
    }

    class Limited(input: InputStream, private var left: Long) : FilterInputStream(input) {
      override fun read(): Int {
        if (left <= 0) return -1
        return super.read().also { if (it >= 0) left-- }
      }

      override fun read(b: ByteArray, off: Int, len: Int): Int {
        if (left <= 0) return -1
        val n = super.read(b, off, minOf(len.toLong(), left).toInt())
        if (n > 0) left -= n
        return n
      }
    }

    fun readFully(input: InputStream, buf: ByteArray) {
      var off = 0
      while (off < buf.size) {
        val n = input.read(buf, off, buf.size - off)
        if (n < 0) throw java.io.EOFException("Truncated LZMA header")
        off += n
      }
    }
  }

  override fun close() = zf.close()
}

/**
 * The entry name read with [charset], strictly: Commons Compress puts "?" in
 * place of bytes that are not valid UTF-8, so a name from an old Windows zip
 * would come out wrong instead of failing. Here it throws
 * IllegalArgumentException, as java.util.zip did, and the callers retry with
 * the legacy code page.
 */
internal fun strictEntryName(entry: ZipEntry, charset: Charset): String {
  if (entry !is ZipArchiveEntry || charset != Charsets.UTF_8 || entry.generalPurposeBit.usesUTF8ForNames()) {
    return entry.name
  }
  val raw = entry.rawName ?: return entry.name
  return try {
    Charsets.UTF_8.newDecoder()
      .onMalformedInput(CodingErrorAction.REPORT)
      .onUnmappableCharacter(CodingErrorAction.REPORT)
      .decode(ByteBuffer.wrap(raw)).toString()
  } catch (e: CharacterCodingException) {
    throw IllegalArgumentException("Zip entry name is not UTF-8", e)
  }
}
