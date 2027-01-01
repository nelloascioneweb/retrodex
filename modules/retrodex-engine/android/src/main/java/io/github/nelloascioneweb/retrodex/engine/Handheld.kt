package io.github.nelloascioneweb.retrodex.engine

import android.content.ContentResolver
import android.graphics.Bitmap
import android.net.Uri
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.RandomAccessFile
import java.util.zip.CRC32
import java.util.zip.ZipInputStream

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

  /** Sizes of the memory of a cartridge; some emulators add the clock after it. */
  private val SAVE_SIZES = setOf(512, 8 shl 10, 32 shl 10, 64 shl 10, 128 shl 10, 256 shl 10, 512 shl 10, 1 shl 20, 2 shl 20, 4 shl 20, 8 shl 20)
  private val CLOCK_SIZES = setOf(0, 16, 44, 48)

  /**
   * The cartridge save in a picked file, or null. Not only by its name: some
   * emulators export it without an extension, or it comes inside a zip.
   */
  fun cartridgeSave(name: String, data: ByteArray): ByteArray? {
    if (!isZipData(data)) return plainSave(name, data)
    var guess: ByteArray? = null
    var guesses = 0
    try {
      // Only names without the UTF-8 mark are read as Latin-1: any byte is a letter there.
      ZipInputStream(data.inputStream(), Charsets.ISO_8859_1).use { zip ->
        while (true) {
          val entry = zip.nextEntry ?: break
          if (entry.isDirectory || isJunk(entry.name)) continue
          val save = plainSave(entry.name, readAtMost(zip, MAX_SAVE_BYTES + 1)) ?: continue
          if (extOf(entry.name) in saveExtensions) return save
          guess = save
          guesses++
        }
      }
    } catch (e: IOException) {
      return null
    }
    return guess.takeIf { guesses == 1 }
  }

  private fun extOf(name: String) = name.substringAfterLast('/').substringAfterLast('.', "").lowercase()

  private fun isZipData(data: ByteArray) =
    looksLikeZip(data) && data.size >= 4 && data[2] == 3.toByte() && data[3] == 4.toByte()

  private fun plainSave(name: String, data: ByteArray): ByteArray? {
    if (data.isEmpty() || data.size > MAX_SAVE_BYTES || isZipData(data)) return null
    val save = stripDesmumeFooter(data)
    if (extOf(name) in saveExtensions) return save.takeIf { it.isNotEmpty() }
    if (systemOf(name) != null || isPatchName(name)) return null
    return save.takeIf { s -> CLOCK_SIZES.any { s.size - it in SAVE_SIZES } }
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

  /** The title of a ROM: its file's name, with the short names some hacks are given written in full. */
  fun romTitle(fileName: String, code: String): String {
    val title = titleFromName(fileName)
    return if (code == "IMWE") title.replace(Regex("\\bBB2\\b", RegexOption.IGNORE_CASE), "Boundless Black 2") else title
  }

  /** Words of the game's own text that tell the language. */
  private val common = mapOf(
    "ITA" to setOf("che", "non", "sono", "della", "anche"),
    "ESP" to setOf("que", "los", "pero", "para", "muy"),
    "FRA" to setOf("les", "est", "vous", "dans", "pour"),
    "DEU" to setOf("und", "der", "ist", "nicht", "das")
  )

  /**
   * Language of a DS Black, White, Black 2 or White 2, translations by fans
   * too, from the words of the game: the file's name often does not say it.
   * Null when it is English or cannot be read.
   */
  fun romLanguage(rom: File, system: String): String? {
    if (system != "nds") return null
    return try {
      RandomAccessFile(rom, "r").use { f -> languageOf(f) }
    } catch (e: IndexOutOfBoundsException) {
      null // a ROM made another way
    } catch (e: IOException) {
      null
    }
  }

  private class Bytes(val b: ByteArray) {
    fun u8(at: Int) = b[at].toInt() and 0xff
    fun u16(at: Int) = u8(at) or (u8(at + 1) shl 8)
    fun u32(at: Int) = u16(at) or (u16(at + 2) shl 16)
    fun text(at: Int, n: Int): String {
      if (at < 0 || at + n > b.size) throw IndexOutOfBoundsException()
      return String(b, at, n, Charsets.ISO_8859_1)
    }
  }

  private fun languageOf(f: RandomAccessFile): String? {
    fun read(at: Int, n: Int): Bytes {
      if (at < 0 || n < 0 || n > (8 shl 20)) throw IndexOutOfBoundsException()
      val b = ByteArray(n)
      f.seek(at.toLong())
      f.readFully(b)
      return Bytes(b)
    }
    val head = read(0, 0x50)
    val code = head.text(0x0C, 4)
    if (!code.startsWith("IR") && code != "IMWE") return null
    // The names of files and folders, down to a/0/0/2.
    val names = read(head.u32(0x40), head.u32(0x44))
    var id = 0xF000
    for (want in listOf("a", "0", "0", "2")) {
      val dir = (id and 0xfff) * 8
      var at = names.u32(dir)
      var file = names.u16(dir + 4)
      id = -1
      while (id < 0) {
        val n = names.u8(at) and 0x7f
        if (n == 0) return null
        val folder = names.u8(at) > 0x7f
        val found = names.text(at + 1, n) == want
        at += 1 + n
        if (found) id = if (folder) names.u16(at) else file
        if (folder) at += 2 else file++
      }
    }
    val place = read(head.u32(0x48) + id * 8, 8)
    val pack = read(place.u32(0), place.u32(4) - place.u32(0))
    val second = 16 + pack.u32(20)
    val data = second + pack.u32(second + 4) + 8
    val all = StringBuilder()
    for (t in 0 until minOf(pack.u16(24), 40)) {
      val start = data + pack.u32(28 + t * 8)
      val lines = start + pack.u32(start + 12)
      for (i in 0 until pack.u16(start + 2)) {
        var at = lines + pack.u32(lines + 4 + i * 8)
        var key = (0x7C89 + i * 0x2983) and 0xffff
        repeat(pack.u16(lines + 8 + i * 8)) {
          all.append((pack.u16(at) xor key).toChar())
          key = ((key shl 3) or (key shr 13)) and 0xffff
          at += 2
        }
        all.append(' ')
      }
    }
    val words = all.toString().lowercase().split(Regex("[^a-zà-ÿ]+"))
    val count = common.mapValues { (_, list) -> words.count { it in list } }.entries.sortedByDescending { it.value }
    return if (count[0].value >= 50 && count[0].value > 2 * count[1].value) count[0].key else null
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
