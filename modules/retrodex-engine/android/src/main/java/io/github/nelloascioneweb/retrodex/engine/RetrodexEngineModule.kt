package io.github.nelloascioneweb.retrodex.engine

import android.app.Activity
import android.app.UiModeManager
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import android.util.Log
import com.mkxpz.MainActivity
import com.mkxpz.launcher.SaveTransfer
import expo.modules.kotlin.Promise
import expo.modules.kotlin.exception.CodedException
import expo.modules.kotlin.exception.Exceptions
import expo.modules.kotlin.modules.Module
import expo.modules.kotlin.modules.ModuleDefinition
import java.io.File
import java.io.IOException
import java.nio.charset.Charset
import java.io.FilterInputStream
import java.io.InputStream
import java.util.zip.ZipEntry
import org.json.JSONObject

/**
 * Bridge between the Expo app and the mkxp-z engine activity.
 *
 * Games live in the app's external files folder, under "games/<name>/"
 * (on the phone: Android/data/io.github.nelloascioneweb.retrodex/files/games),
 * which can be filled from a PC over USB without extra permissions.
 */
class RetrodexEngineModule : Module() {
  private var pendingPick: Promise? = null

  /**
   * Charset for zips made on Windows without the UTF-8 flag. CP850 (Western
   * Europe) matches CP437 for lower-case accents and also gets the upper-case
   * ones right (e.g. "GUÍA"); CP437 if the phone lacks it.
   */
  private val legacyZipCharset: Charset by lazy {
    try {
      Charset.forName("IBM850")
    } catch (e: Exception) {
      Charset.forName("IBM437")
    }
  }

  /**
   * Name of a zip entry, with "/" separators. Up to Android 14 reading a
   * non-UTF-8 name as UTF-8 throws IllegalArgumentException, and the callers
   * then retry with [legacyZipCharset]. Newer versions (seen on Android 16)
   * silently put U+FFFD in place of the accents instead, so the game no longer
   * finds the file (Re:Union: "Propriétaire.png", "Arène_eau.png"). Throwing
   * the same exception here makes the retry work on every version.
   */
  private fun zipName(entry: ZipEntry, charset: Charset): String {
    val name = strictEntryName(entry, charset)
    if (charset == Charsets.UTF_8 && name.contains('\uFFFD')) {
      throw IllegalArgumentException("Zip entry name is not UTF-8: $name")
    }
    return name.replace('\\', '/')
  }
  private var pendingSaves: Pair<Promise, String>? = null
  /** The player holds the phone upright for RPG and GBA games (Settings, "Games screen"). */
  private var upright = false
  private var pendingCover: Pair<Promise, String>? = null

  /** A screen that can be held upright, with buttons to touch: not a TV, not a Chromebook. */
  private fun canStand(): Boolean {
    val mode = (context.getSystemService(Context.UI_MODE_SERVICE) as UiModeManager).currentModeType
    val features = context.packageManager
    return mode != Configuration.UI_MODE_TYPE_TELEVISION && features.hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN) &&
      !features.hasSystemFeature("org.chromium.arc.device_management")
  }

  private class CountingStream(input: InputStream) : FilterInputStream(input) {
    var count = 0L
    override fun read(): Int = super.read().also { if (it >= 0) count++ }
    override fun read(b: ByteArray, off: Int, len: Int): Int =
      super.read(b, off, len).also { if (it > 0) count += it }
  }

  private fun findGameFolder(dir: File): File? = InstalledGames.find(dir)

  /** Streams a zip (from the system file picker) into [dest]. */
  private fun extractZipStream(uri: Uri, dest: File, charset: java.nio.charset.Charset, size: Long, key: String) {
    val resolver = context.contentResolver
    val root = dest.canonicalFile
    root.mkdirs()
    val raw = resolver.openInputStream(uri) ?: throw IOException("Cannot open the file")
    val counting = CountingStream(raw.buffered(1024 * 1024))
    ZipInputStream(counting, charset).use { zip ->
      val buffer = ByteArray(256 * 1024)
      var files = 0
      var lastReport = 0L
      while (true) {
        val entry = zip.nextEntry ?: break
        val name = zipName(entry, charset)
        val out = File(root, name).canonicalFile
        if (!out.path.startsWith(root.path + File.separator)) {
          throw IOException("Invalid path in archive: $name")
        }
        if (entry.isDirectory) {
          out.mkdirs()
        } else {
          out.parentFile?.mkdirs()
          out.outputStream().use { output ->
            while (true) {
              val n = zip.read(buffer)
              if (n < 0) break
              output.write(buffer, 0, n)
            }
          }
          files++
        }
        if (counting.count - lastReport > 8L * 1024 * 1024) {
          lastReport = counting.count
          sendEvent("onExtractProgress", mapOf("path" to key, "done" to counting.count.toDouble(), "total" to size.toDouble(), "files" to files))
        }
      }
    }
  }
  private val context
    get() = appContext.reactContext ?: throw Exceptions.ReactContextLost()

  private fun gamesDir(): File = InstalledGames.byHand(context)

  private fun importedGamesDir(): File = InstalledGames.imported(context)

  private fun saveFolders(): SaveFolders = InstalledGames.saveFolders(context)

  private fun readTitle(ini: File): String? = try {
    ini.readLines(Charsets.UTF_8)
      .map { it.trim().trimStart('﻿') }
      .firstOrNull { it.startsWith("Title=", ignoreCase = true) }
      ?.substringAfter('=')
      ?.trim()
      ?.takeIf { it.isNotEmpty() }
  } catch (e: Exception) {
    null
  }

  /**
   * Picture to show as the game's cover, from Graphics/Titles: a poster or
   * cover illustration if the game ships one (e.g. Re:Union's poster.png),
   * then the title screen (a file named like "title"), otherwise the largest image.
   * Null when the graphics are packed in an encrypted archive.
   */
  /** Folder with the cover art chosen or downloaded for a game (outside the game folder). */
  private fun artDir(game: File): File = File(
    File(context.filesDir, "art"),
    try {
      saveFolders().of(game)
    } catch (e: java.io.UncheckedIOException) {
      game.name // only pictures: the Library must open
    }
  )

  private val artKinds = listOf("custom", "hero", "grid")

  /** Newest art file of a kind ("custom", "hero", "grid"): names are <kind>-<time>.<ext>. */
  private fun artFile(game: File, kind: String): File? =
    artDir(game).listFiles()
      ?.filter { it.isFile && it.name.startsWith("$kind-") && !it.name.endsWith(".part") }
      ?.maxByOrNull { it.lastModified() }

  private fun readArtInfo(game: File): JSONObject = try {
    JSONObject(File(artDir(game), "art.json").readText(Charsets.UTF_8))
  } catch (e: Exception) {
    JSONObject()
  }

  /** Replaces the art of one kind with +source+ (copied), keeping a fresh name so image caches refresh. */
  private fun storeArt(game: File, kind: String, ext: String, credit: String?, write: (File) -> Unit) {
    val dir = artDir(game).apply { mkdirs() }
    val safeExt = ext.lowercase().takeIf { it in setOf("png", "jpg", "jpeg", "webp", "gif") } ?: "png"
    val tmp = File(dir, "$kind-${System.currentTimeMillis()}.$safeExt.part")
    try {
      write(tmp)
      if (tmp.length() == 0L) throw IOException("Empty image")
      // Old art of this kind (not the file just written).
      dir.listFiles()?.filter { it.name.startsWith("$kind-") && it != tmp }?.forEach { it.delete() }
      val dest = File(dir, tmp.name.removeSuffix(".part"))
      if (!tmp.renameTo(dest)) throw IOException("Could not save $dest")
      val info = readArtInfo(game)
      if (credit.isNullOrEmpty()) info.remove("${kind}Credit") else info.put("${kind}Credit", credit)
      File(dir, "art.json").writeText(info.toString(), Charsets.UTF_8)
    } finally {
      tmp.delete()
    }
  }

  private fun findCover(game: File): String? {
    val titles = File(game, "Graphics/Titles").takeIf { it.isDirectory }
      ?: game.listFiles()?.firstOrNull { it.isDirectory && it.name.equals("Graphics", true) }
        ?.listFiles()?.firstOrNull { it.isDirectory && it.name.equals("Titles", true) }
      ?: return null
    val images = titles.listFiles()
      ?.filter { it.isFile && it.extension.lowercase() in setOf("png", "jpg", "jpeg", "bmp") }
      ?: return null
    val art = listOf("poster", "cover", "keyart", "key_art", "artwork")
    return (art.firstNotNullOfOrNull { a -> images.firstOrNull { it.nameWithoutExtension.equals(a, true) } }
      ?: images.firstOrNull { it.nameWithoutExtension.equals("title", true) }
      ?: images.filter { it.nameWithoutExtension.contains("title", true) }.maxByOrNull { it.length() }
      ?: images.maxByOrNull { it.length() })?.absolutePath
  }

  /**
   * Extracts [zip] into [dest]. If the archive keeps the game inside a folder,
   * that folder level is removed, so Game.ini always ends up in [dest].
   * Existing files are overwritten (a half-finished copy gets completed).
   */
  private fun extractZip(zip: File, dest: File, onProgress: (Int, Int) -> Unit) {
    try {
      extractZip(zip, dest, Charsets.UTF_8, onProgress)
    } catch (e: IllegalArgumentException) {
      // Old Windows zips store non-UTF-8 file names (code page 437).
      extractZip(zip, dest, legacyZipCharset, onProgress)
    }
  }

  private fun extractZip(zip: File, dest: File, charset: Charset, onProgress: (Int, Int) -> Unit) {
    ZipFile(zip, charset).use { zf ->
      val entries = zf.entries().toList().filter { !it.isDirectory }
      val names = entries.map { zipName(it, charset) }
      val prefix = if (names.any { it.equals("Game.ini", ignoreCase = true) }) {
        ""
      } else {
        names.filter { it.substringAfterLast('/').equals("Game.ini", ignoreCase = true) }
          .minByOrNull { it.length }
          ?.substringBeforeLast('/')
          ?.plus("/")
          ?: GameNames.find(names)?.first?.let { p -> names.first { it.startsWith(p, ignoreCase = true) }.take(p.length) }
          ?: ""
      }
      val root = dest.canonicalFile
      root.mkdirs()
      val buffer = ByteArray(256 * 1024)
      entries.forEachIndexed { index, entry ->
        val name = names[index]
        if (name.startsWith(prefix)) {
          val out = File(root, name.removePrefix(prefix)).canonicalFile
          if (!out.path.startsWith(root.path + File.separator)) {
            throw IOException("Invalid path in archive: $name")
          }
          out.parentFile?.mkdirs()
          zf.getInputStream(entry).use { input ->
            out.outputStream().use { output ->
              while (true) {
                val n = input.read(buffer)
                if (n < 0) break
                output.write(buffer, 0, n)
              }
            }
          }
        }
        if (index % 50 == 0 || index == entries.size - 1) onProgress(index + 1, entries.size)
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Archive inspection, patches and Android fixes (import flow, roadmap phase 4)
  // ---------------------------------------------------------------------------

  private data class ZipEntryInfo(val name: String, val size: Long)

  /**
   * [uri] opened for random access, or null when it can only be streamed
   * (cloud providers). Reads through the file descriptor itself: opening
   * /proc/self/fd/N again is refused (EACCES) for Download on Android 11+,
   * which made every check read the whole zip as a stream.
   */
  private fun openSeekable(uri: Uri): java.nio.channels.FileChannel? {
    if (uri.scheme == "file") return java.io.FileInputStream(File(uri.path!!)).channel
    val pfd = try {
      context.contentResolver.openFileDescriptor(uri, "r")
    } catch (e: java.io.FileNotFoundException) {
      null
    } ?: return null
    val channel = android.os.ParcelFileDescriptor.AutoCloseInputStream(pfd).channel
    return try {
      channel.size()
      channel.position(0)
      channel
    } catch (e: IOException) {
      channel.close()
      null
    }
  }

  private fun isSeekable(uri: Uri): Boolean = try {
    openSeekable(uri)?.close() != null
  } catch (e: Exception) {
    false
  }

  /** [uri] as a random-access zip, or null when it can only be streamed. */
  private fun openZipFile(uri: Uri, charset: Charset): ZipFile? {
    val channel = openSeekable(uri) ?: return null
    return try {
      ZipFile(channel, charset)
    } catch (e: Throwable) {
      channel.close()
      throw e
    }
  }

  /** Lists the entries of a picked zip, preferring the (fast) central directory. */
  private fun zipEntries(uri: Uri): List<ZipEntryInfo> {
    val resolver = context.contentResolver
    for (charset in listOf(Charsets.UTF_8, legacyZipCharset)) {
      try {
        val zf = openZipFile(uri, charset) ?: break
        zf.use {
          return zf.entries().toList().filter { !it.isDirectory }
            .map { ZipEntryInfo(zipName(it, charset), maxOf(it.size, 0L)) }
        }
      } catch (e: IllegalArgumentException) {
        continue // file names not in this charset: try the next one
      } catch (e: Exception) {
        break // not seekable: fall back to reading the stream
      }
    }
    for (charset in listOf(Charsets.UTF_8, legacyZipCharset)) {
      try {
        val raw = resolver.openInputStream(uri) ?: throw IOException("Cannot open the file")
        ZipInputStream(raw.buffered(1024 * 1024), charset).use { zip ->
          val list = mutableListOf<ZipEntryInfo>()
          while (true) {
            val entry = zip.nextEntry ?: break
            if (!entry.isDirectory) list.add(ZipEntryInfo(zipName(entry, charset), maxOf(entry.size, 0L)))
          }
          return list
        }
      } catch (e: IllegalArgumentException) {
        continue
      }
    }
    throw IOException("Cannot read the archive")
  }

  /**
   * Charset of the file names of a picked zip, read from its central
   * directory; null when the file can't be opened as seekable. Lets the
   * extraction run once instead of starting again (with the progress bar
   * back at 0) when the names turn out not to be UTF-8.
   */
  private fun zipCharsetOf(uri: Uri): Charset? {
    for (charset in listOf(Charsets.UTF_8, legacyZipCharset)) {
      try {
        val zf = openZipFile(uri, charset) ?: return null
        zf.use {
          zf.entries().toList().forEach { zipName(it, charset) }
          return charset
        }
      } catch (e: IllegalArgumentException) {
        continue
      } catch (e: Exception) {
        return null
      }
    }
    return null
  }

  /** Charsets to try, in order, for the names of [uri]. */
  private fun charsetsFor(uri: Uri): List<Charset> =
    zipCharsetOf(uri)?.let { listOf(it) } ?: listOf(Charsets.UTF_8, legacyZipCharset)

  private val gameMarkers = setOf("game.rgssad", "game.rgss2a", "game.rgss3a")

  /** "game", "mvmz" (RPG Maker MV/MZ, not supported) or "files" (anything else, e.g. a patch). */
  private fun classify(names: List<String>): String {
    val lower = names.map { it.lowercase() }
    val base = lower.map { it.substringAfterLast('/') }
    if (lower.any { it.endsWith("js/rmmz_core.js") || it.endsWith("js/rpg_core.js") || it.startsWith("www/") || it.contains("/www/js/") }) return "mvmz"
    // GBA / GB / DS: a ROM, or a ROM hack patch.
    val real = names.filter { !Handheld.isJunk(it) }
    if (real.any { Handheld.systemOf(it) != null }) return "rom"
    if (real.any { Handheld.isPatchName(it) }) return "rompatch"
    val hasIni = base.any { it == "game.ini" }
    val hasScripts = lower.any { it.endsWith("data/scripts.rxdata") || it.endsWith("data/scripts.rvdata") || it.endsWith("data/scripts.rvdata2") }
    val hasArchive = base.any { it in gameMarkers }
    if (hasIni && (hasScripts || hasArchive) || GameNames.find(names) != null) return "game"
    // An installer whose data Retrodex can apply itself (see AdaptivePatch).
    if (AdaptivePatch.dataPrefix(names) != null) return "files"
    // Any other Windows installer (e.g. a .bat + a PowerShell script)
    // instead of files to copy: it can't be run on the phone.
    return if (onlyInstaller(names) && ownPatchFolder(names) == null) "installer" else "files"
  }

  /** A Windows installer without the usual game folders beside it. */
  private fun onlyInstaller(names: List<String>): Boolean {
    val lower = names.map { it.lowercase() }
    val hasInstaller = lower.any { it.endsWith(".bat") || it.endsWith(".ps1") || it.endsWith(".cmd") || it.endsWith(".exe") }
    val top = setOf("data", "graphics", "audio", "fonts", "plugins")
    return hasInstaller && lower.none { n -> n.split('/').dropLast(1).any { it in top } }
  }

  /**
   * Some games (Reborn, Rejuvenation) load the Ruby files of their own "patch"
   * folder, from "Init" and "Mods". A translation made for it comes with an
   * installer that only copies that folder: this is the folder it is in ("" =
   * top), null when the archive is anything else.
   */
  private fun ownPatchFolder(names: List<String>): String? {
    if (!onlyInstaller(names)) return null
    val file = Regex("((?:.*/)?)patch/(?:init|mods)/[^/]+\\.rb", RegexOption.IGNORE_CASE)
    return names.filter { !Handheld.isJunk(it) }.mapNotNull { file.matchEntire(it)?.groupValues?.get(1) }.minByOrNull { it.length }
  }

  /** ERR_ZIP_PASSWORD for a password-protected zip, ERR_ZIP_UNSUPPORTED for a rare method. */
  private fun unsupportedZip(e: org.apache.commons.compress.archivers.zip.UnsupportedZipFeatureException) =
    if (e.feature == org.apache.commons.compress.archivers.zip.UnsupportedZipFeatureException.Feature.ENCRYPTION) {
      CodedException("ERR_ZIP_PASSWORD", e.message ?: "Encrypted zip", e)
    } else {
      CodedException("ERR_ZIP_UNSUPPORTED", e.message ?: "Unsupported zip", e)
    }

  /**
   * Runs [block], turning errors from a truncated or damaged zip (typically a
   * file chosen while it was still downloading) into ERR_ZIP_INCOMPLETE, so
   * the app can explain it in plain words.
   */
  private fun <T> zipErrors(block: () -> T): T = try {
    block()
  } catch (e: CodedException) {
    throw e
  } catch (e: org.apache.commons.compress.archivers.zip.UnsupportedZipFeatureException) {
    // Password-protected zips and rare methods (PPMd, AES…).
    throw unsupportedZip(e)
  } catch (e: java.util.zip.ZipException) {
    throw CodedException("ERR_ZIP_INCOMPLETE", e.message ?: "Damaged zip", e)
  } catch (e: java.io.EOFException) {
    throw CodedException("ERR_ZIP_INCOMPLETE", e.message ?: "Truncated zip", e)
  } catch (e: IOException) {
    // Commons Compress reports a cut-off zip as "Truncated ZIP file".
    if (e.message?.contains("Truncated", ignoreCase = true) == true) {
      throw CodedException("ERR_ZIP_INCOMPLETE", e.message ?: "Truncated zip", e)
    }
    throw e
  } catch (e: SecurityException) {
    // The permission to read the picked file is gone (the app was restarted,
    // or the file was replaced): it must be chosen again.
    throw CodedException("ERR_FILE_ACCESS", e.message ?: "No access to the file", e)
  }

  // ---------------------------------------------------------------------------
  // Picked zips made ready before reading: cloud copies and zips inside zips
  // ---------------------------------------------------------------------------

  /**
   * A picked zip after [prepareZip]: a local file to read instead of the
   * picked document (a one-time copy of a cloud file, or a zip that was
   * inside the picked one). [inner] is that inner zip's name.
   */
  private class Prepared(val uri: Uri, val size: Long, val inner: String?, val files: List<File>)

  private val prepared = java.util.concurrent.ConcurrentHashMap<String, Prepared>()

  /** Document providers that serve files already on the phone (read in place). */
  private val localAuthorities = setOf(
    "com.android.externalstorage.documents",
    "com.android.providers.downloads.documents",
    "com.android.providers.media.documents",
    "media",
    "downloads",
  )

  private fun isLocal(uri: Uri) = uri.scheme == "file" || uri.authority in localAuthorities

  /**
   * Not in the cache: short of space, Android empties it even while the app
   * writes there, and a big .rar was gone by the time it was read (report 317).
   */
  private fun importCacheDir(): File = File(context.noBackupFilesDir, "import").apply { mkdirs() }

  private fun newCacheFile(): File =
    File(importCacheDir(), "${System.currentTimeMillis()}-${(1000..9999).random()}.zip")

  /** The zip to read for a picked document: its prepared copy, or the document itself. */
  private fun sourceFor(uriString: String): Uri = prepared[uriString]?.uri ?: Uri.parse(uriString)

  private fun releasePrepared(uriString: String) {
    prepared.remove(uriString)?.files?.forEach { it.delete() }
  }

  /**
   * Copies a document that is not on the phone (Google Drive, OneDrive…) into
   * the cache once, so the rest of the import reads a local file instead of
   * downloading it again for every pass. A broken download becomes
   * ERR_CLOUD_READ, which the app explains in plain words.
   */
  private fun copyToCache(uri: Uri, key: String, size: Long, dest: File) {
    try {
      val input = context.contentResolver.openInputStream(uri) ?: throw IOException("Cannot open the file")
      input.use { i ->
        dest.outputStream().use { o ->
          val buffer = ByteArray(1024 * 1024)
          var done = 0L
          var last = 0L
          while (true) {
            val n = i.read(buffer)
            if (n < 0) break
            o.write(buffer, 0, n)
            done += n
            if (done - last > 2L * 1024 * 1024) {
              last = done
              sendEvent("onExtractProgress", mapOf("path" to key, "phase" to "download", "done" to done.toDouble(), "total" to size.toDouble()))
            }
          }
        }
      }
    } catch (e: Exception) {
      dest.delete()
      throw CodedException("ERR_CLOUD_READ", "${uri.authority}: ${e.message ?: e.javaClass.simpleName}", e)
    }
    if (size > 0 && dest.length() < size) {
      val got = dest.length()
      dest.delete()
      throw CodedException("ERR_CLOUD_READ", "${uri.authority}: copied $got of $size bytes", null)
    }
  }

  /** Runs [block] on [uri] opened as a seekable zip, retrying file names with the Windows charset. */
  private fun <T> withZipFile(uri: Uri, block: (ZipFile, Charset) -> T): T {
    for (charset in listOf(Charsets.UTF_8, legacyZipCharset)) {
      try {
        val zf = openZipFile(uri, charset) ?: throw IOException("Cannot open the file for random access")
        return zf.use { block(it, charset) }
      } catch (e: IllegalArgumentException) {
        continue
      }
    }
    throw IOException("Cannot read the archive")
  }

  /** Files that may sit next to the zips in a wrapper archive (readmes, links, pictures). */
  private val wrapperExtras = setOf("txt", "md", "url", "nfo", "htm", "html", "pdf", "rtf", "jpg", "jpeg", "png", "gif", "webp", "lnk", "db")

  /**
   * The zips inside an archive that holds only zips (plus readmes and the
   * like), e.g. a game zipped again for sharing. Null for any other archive.
   */
  private fun innerZips(entries: List<ZipEntryInfo>): List<ZipEntryInfo>? {
    val real = entries.filter { !it.name.startsWith("__MACOSX/") && !it.name.substringAfterLast('/').startsWith("._") }
    val zips = real.filter { isArchiveName(it.name) }
    if (zips.isEmpty()) return null
    val others = real.filter {
      !isArchiveName(it.name) && it.name.substringAfterLast('.', "").lowercase() !in wrapperExtras
    }
    return if (others.isEmpty()) zips else null
  }

  private fun isArchiveName(name: String) =
    name.substringAfterLast('.', "").lowercase() in setOf("zip", "rar", "7z")

  /** Names inside a zip that is itself an entry of [zf] (read as a stream, nothing written). */
  private fun innerNames(zf: ZipFile, entry: ZipEntry): List<String> {
    for (charset in listOf(Charsets.UTF_8, legacyZipCharset)) {
      try {
        ZipInputStream(zf.getInputStream(entry).buffered(1024 * 1024), charset).use { zip ->
          val list = mutableListOf<String>()
          while (true) {
            val e = zip.nextEntry ?: break
            if (!e.isDirectory) list.add(zipName(e, charset))
          }
          return list
        }
      } catch (e: IllegalArgumentException) {
        continue
      }
    }
    return emptyList()
  }

  /**
   * Picks the inner zip to use: for the game slot the first one holding a
   * game, for the patch slot the first one that is not a game; otherwise the
   * largest. Then copies it out to the cache with progress ("unpack").
   */
  private fun extractInnerZip(uri: Uri, candidates: List<ZipEntryInfo>, want: String, key: String, dest: File): String {
    if (uri.scheme != "file") {
      // A document that can't be read with random access (cloud
      // providers): read it as a stream, in one pass.
      if (!isSeekable(uri)) return extractInnerZipStream(uri, candidates, want, key, dest)
    }
    return withZipFile(uri) { zf, charset ->
      val entries = zf.entries().toList().filter { !it.isDirectory }
      val byName = entries.associateBy { zipName(it, charset) }
      val sorted = candidates.sortedByDescending { it.size }.mapNotNull { c -> byName[c.name]?.let { c.name to it } }
      if (sorted.isEmpty()) throw IOException("Inner zip not found")
      val chosen = if (sorted.size == 1) {
        sorted[0]
      } else {
        sorted.firstOrNull { (n, e) ->
          // A .rar or .7z can't be looked into here: only the largest fallback.
          if (!n.endsWith(".zip", ignoreCase = true)) return@firstOrNull false
          val kind = classify(innerNames(zf, e))
          if (want == "patch") kind == "files" || kind == "installer" else kind == "game"
        } ?: sorted[0]
      }
      val entry = chosen.second
      val total = maxOf(entry.size, 0L)
      zf.getInputStream(entry).use { copyWithProgress(it, dest, key, total) }
      chosen.first.substringAfterLast('/')
    }
  }

  /** Copies [input] to [dest], sending "unpack" progress for [key]. */
  private fun copyWithProgress(input: java.io.InputStream, dest: File, key: String, total: Long) {
    dest.outputStream().use { output ->
      val buffer = ByteArray(1024 * 1024)
      var done = 0L
      var last = 0L
      while (true) {
        val n = input.read(buffer)
        if (n < 0) break
        output.write(buffer, 0, n)
        done += n
        if (done - last > 4L * 1024 * 1024) {
          last = done
          sendEvent("onExtractProgress", mapOf("path" to key, "phase" to "unpack", "done" to done.toDouble(), "total" to total.toDouble()))
        }
      }
    }
  }

  /**
   * Rewrites a zip that has LZMA (14) or XZ (95) entries as a plain zip at
   * [dest], with UTF-8 names ("unpack" progress for [key]). Those methods
   * can't be read as a stream, which the rest of the import does. False
   * when the zip has none, or can't be opened with random access.
   */
  private fun repackZip(uri: Uri, dest: File, key: String): Boolean {
    if (!isSeekable(uri)) return false
    return withZipFile(uri) { zf, charset ->
      val entries = zf.entries().toList()
      if (entries.none { it.method == 14 || it.method == 95 }) return@withZipFile false
      val files = entries.filter { !it.isDirectory }
      val total = files.sumOf { maxOf(it.size, 0L) }.toDouble()
      try {
        java.util.zip.ZipOutputStream(dest.outputStream().buffered(1024 * 1024)).use { out ->
          out.setLevel(0)
          val buffer = ByteArray(1024 * 1024)
          var done = 0L
          var last = 0L
          val seen = HashSet<String>()
          for (entry in files) {
            val name = zipName(entry, charset).trimStart('/')
            if (name.isEmpty() || !seen.add(name)) continue
            out.putNextEntry(ZipEntry(name))
            zf.getInputStream(entry).use { input ->
              while (true) {
                val n = input.read(buffer)
                if (n < 0) break
                out.write(buffer, 0, n)
                done += n
                if (done - last > 4L * 1024 * 1024) {
                  last = done
                  sendEvent("onExtractProgress", mapOf("path" to key, "phase" to "unpack", "done" to done.toDouble(), "total" to total))
                }
              }
            }
            out.closeEntry()
          }
        }
      } catch (e: Exception) {
        dest.delete()
        throw e
      }
      true
    }
  }

  /**
   * Turns a .rar, a .7z or an installer at [uri] into a zip at [dest] ("unpack" progress for
   * [key]); false when [uri] is not one of those. A password-protected
   * archive is ERR_ZIP_PASSWORD, a damaged one ERR_ZIP_INCOMPLETE, a program
   * that is not an installer Retrodex can open ERR_INSTALLER.
   */
  private fun unpackArchive(uri: Uri, dest: File, key: String): Boolean {
    val kind = NativeArchive.kindOf(Handheld.readHead(context.contentResolver, uri, NativeArchive.HEAD)) ?: return false
    val pfd = (if (uri.scheme == "file") {
      android.os.ParcelFileDescriptor.open(File(uri.path!!), android.os.ParcelFileDescriptor.MODE_READ_ONLY)
    } else {
      context.contentResolver.openFileDescriptor(uri, "r")
    }) ?: throw IOException("Cannot open the file")
    pfd.use {
      val total = it.statSize.toDouble()
      try {
        NativeArchive.toZip(it, dest) { done ->
          sendEvent("onExtractProgress", mapOf("path" to key, "phase" to "unpack", "done" to done.toDouble(), "total" to total))
        }
      } catch (e: NativeArchive.Encrypted) {
        throw CodedException("ERR_ZIP_PASSWORD", "$kind: ${e.message}", e)
      } catch (e: IOException) {
        if (e.message == "librdxarchive is missing") throw e
        if (e.message?.startsWith("installer:") == true) throw CodedException("ERR_INSTALLER", "$kind: ${e.message}", e)
        throw CodedException("ERR_ZIP_INCOMPLETE", "$kind: ${e.message ?: "Damaged archive"}", e)
      }
    }
    return true
  }

  /**
   * [extractInnerZip] for a document that can only be read as a stream: one
   * pass over the archive, copying each candidate out and keeping the first
   * that fits [want] (or else the largest), so at most two copies exist.
   */
  private fun extractInnerZipStream(uri: Uri, candidates: List<ZipEntryInfo>, want: String, key: String, dest: File): String {
    val wanted = candidates.map { it.name }.toSet()
    for (charset in listOf(Charsets.UTF_8, legacyZipCharset)) {
      var best: Pair<String, File>? = null
      val temp = File(dest.path + ".part")
      try {
        val raw = context.contentResolver.openInputStream(uri) ?: throw IOException("Cannot open the file")
        ZipInputStream(raw.buffered(1024 * 1024), charset).use { zip ->
          while (true) {
            val entry = zip.nextEntry ?: break
            if (entry.isDirectory) continue
            val name = zipName(entry, charset)
            if (name !in wanted) continue
            val size = candidates.first { it.name == name }.size
            copyWithProgress(zip, temp, key, size)
            val fits = candidates.size == 1 || name.endsWith(".zip", ignoreCase = true) && run {
              val kind = classify(zipNamesOf(temp))
              if (want == "patch") kind == "files" || kind == "installer" else kind == "game"
            }
            val kept = best
            if (fits || kept == null || temp.length() > kept.second.length()) {
              dest.delete()
              if (!temp.renameTo(dest)) throw IOException("Cannot keep the inner zip")
              best = name to dest
            }
            if (fits) break
          }
        }
        temp.delete()
        val found = best ?: throw IOException("Inner zip not found")
        return found.first.substringAfterLast('/')
      } catch (e: IllegalArgumentException) {
        temp.delete()
        dest.delete()
        continue
      }
    }
    throw IOException("Cannot read the archive")
  }

  /** Names inside a local zip file (empty when it can't be read). */
  private fun zipNamesOf(file: File): List<String> {
    for (charset in listOf(Charsets.UTF_8, legacyZipCharset)) {
      try {
        return ZipFile(file, charset).use { zf -> zf.entries().toList().filter { !it.isDirectory }.map { zipName(it, charset) } }
      } catch (e: IllegalArgumentException) {
        continue
      } catch (e: Exception) {
        return emptyList()
      }
    }
    return emptyList()
  }

  /** Language of a translation patch from the archive and readme names (e.g. "ITA"). */
  private fun guessLanguage(archiveName: String, names: List<String>): String? {
    val inside = names.map { it.substringAfterLast('/').lowercase() }
    // Several of these: the game itself lets the player choose the language.
    val choice = inside.filter { Regex("(english|italian|spanish|french|german|portuguese|chinese|japanese|korean)\\.dat").matches(it) }.toSet()
    val words = (listOf(archiveName) + if (choice.size > 1) inside - choice else inside)
      .joinToString(" ").lowercase()
    val rules = listOf(
      "ITA" to listOf("ita", "italian", "italiano", "leggimi", "traduzione"),
      "ESP" to listOf("esp", "spa", "spanish", "espanol", "español", "leeme", "léeme", "traduccion", "traducción"),
      "FRA" to listOf("fra", "fre", "french", "francais", "français", "lisezmoi", "lisez-moi"),
      "DEU" to listOf("deu", "ger", "german", "deutsch", "liesmich"),
      "POR" to listOf("por", "ptbr", "pt-br", "portuguese", "portugues", "português", "leia-me", "leiame"),
    )
    for ((code, keys) in rules) {
      if (keys.any { k -> Regex("(^|[^a-zà-ü])" + Regex.escape(k) + "($|[^a-zà-ü])").containsMatchIn(words) }) return code
    }
    return null
  }

  /** Patch author from names like "Re Union ITA by itsDEEZ.zip". */
  private fun guessAuthor(archiveName: String): String? =
    Regex("(?i)(?:^|[ _.-])(?:by|di|por|par|von)[ _]+([A-Za-z0-9][A-Za-z0-9_.-]{1,30})")
      .find(archiveName.substringBeforeLast('.'))?.groupValues?.get(1)?.trimEnd('.', '_', '-')

  /**
   * Folder inside the patch that corresponds to the game folder: the prefix
   * whose files best match the game's top-level entries (Data, Graphics…).
   */
  private fun patchRoot(names: List<String>, game: File): String {
    val here = (game.list() ?: emptyArray()).map { it.lowercase() }
    // Uranium.ini here: Uranium.rgssad in the patch is the game's (see GameNames).
    val top = here.toSet() + here.filter { it.endsWith(".ini") }.map { it.removeSuffix(".ini") + ".rgssad" } +
      setOf("data", "graphics", "audio", "fonts", "plugins", "game.ini")
    val prefixes = names.flatMap { n ->
      val parts = n.split('/').dropLast(1)
      (0..parts.size).map { i -> parts.take(i).joinToString("") { "$it/" } }
    }.toSet()
    val archive = Regex("[^/]+\\.rgss(ad|2a|3a)", RegexOption.IGNORE_CASE)
    return prefixes.maxByOrNull { prefix ->
      val here = names.filter { it.startsWith(prefix) }.map { it.removePrefix(prefix) }
        .filter { it.substringBefore('/').lowercase() in top }
      // The game's archive says where the game folder is, also when a folder of the
      // patch beside it ("Italiano/Graphics") holds more pictures than "Graphics".
      here.size * 1000 - prefix.length + if (here.any { archive.matches(it) }) names.size * 1000 else 0
    } ?: ""
  }

  /**
   * A patch shipped as a Windows installer that adapts the translation to the
   * player's game version (see [AdaptivePatch]): extracts its data folder to
   * the cache, runs the same steps as the installer, then removes the copy.
   */
  private fun applyAdaptivePatch(uri: Uri, uriString: String, name: String, size: Double, game: File, names: List<String>, prefix: String): Int {
    val work = File(importCacheDir(), "adaptive-patch").canonicalFile
    work.deleteRecursively()
    work.mkdirs()
    try {
      for (charset in listOf(Charsets.UTF_8, legacyZipCharset)) {
        try {
          val raw = context.contentResolver.openInputStream(uri) ?: throw IOException("Cannot open the file")
          val counting = CountingStream(raw.buffered(1024 * 1024))
          ZipInputStream(counting, charset).use { zip ->
            val buffer = ByteArray(256 * 1024)
            var lastReport = 0L
            while (true) {
              val entry = zip.nextEntry ?: break
              val entryName = zipName(entry, charset)
              if (entry.isDirectory || !entryName.startsWith(prefix)) continue
              val out = File(work, entryName.removePrefix(prefix)).canonicalFile
              if (!out.path.startsWith(work.path + File.separator)) throw IOException("Invalid path in archive: $entryName")
              out.parentFile?.mkdirs()
              out.outputStream().use { output ->
                while (true) {
                  val n = zip.read(buffer)
                  if (n < 0) break
                  output.write(buffer, 0, n)
                }
              }
              if (counting.count - lastReport > 2L * 1024 * 1024) {
                lastReport = counting.count
                // the extraction is the first half of the bar, adapting the game the second
                sendEvent("onExtractProgress", mapOf("path" to uriString, "done" to counting.count / 2.0, "total" to size, "files" to 0))
              }
            }
          }
          break
        } catch (e: IllegalArgumentException) {
          work.deleteRecursively()
          work.mkdirs()
          continue
        } catch (e: org.apache.commons.compress.archivers.zip.UnsupportedZipFeatureException) {
          // Password-protected zips and rare methods (PPMd, AES…).
          throw unsupportedZip(e)
        } catch (e: java.util.zip.ZipException) {
          throw CodedException("ERR_ZIP_INCOMPLETE", e.message ?: "Damaged zip", e)
        } catch (e: java.io.EOFException) {
          throw CodedException("ERR_ZIP_INCOMPLETE", e.message ?: "Truncated zip", e)
        } catch (e: IOException) {
          // Commons Compress reports a cut-off zip as "Truncated ZIP file".
          if (e.message?.contains("Truncated", ignoreCase = true) == true) {
            throw CodedException("ERR_ZIP_INCOMPLETE", e.message ?: "Truncated zip", e)
          }
          throw e
        }
      }
      val steps = listOf("scripts", "messages", "maps", "pictures", "writing")
      val cache = mutableMapOf<File, Map<String, String>>()
      val result = try {
        AdaptivePatch(game, work, { resolveCaseInsensitive(game, it, cache) }) { step ->
          val i = steps.indexOf(step)
          if (i >= 0) {
            sendEvent("onExtractProgress", mapOf("path" to uriString, "done" to size * (0.5 + 0.5 * (i + 1) / (steps.size + 1)), "total" to size, "files" to 0))
          }
        }.install()
      } catch (e: AdaptivePatch.Stop) {
        throw CodedException(e.code, e.message ?: e.code, e)
      }
      sendEvent("onExtractProgress", mapOf("path" to uriString, "done" to size, "total" to size, "files" to result.filesChanged))
      prepareForAndroid(game)
      writeMeta(game) { meta ->
        meta.put("patchName", name).put("patchFiles", result.filesChanged).put("patchedAt", System.currentTimeMillis())
          .put("patchUnknownSentences", result.unknownSentences).put("patchNotes", result.notes)
        guessLanguage(name, names)?.let { meta.put("patchLanguage", it) } ?: meta.remove("patchLanguage")
        guessAuthor(name)?.let { meta.put("patchAuthor", it) } ?: meta.remove("patchAuthor")
      }
      Log.i("Retrodex", "Adaptive patch $name: version=${result.version} ready=${result.readyFiles} files=${result.filesChanged} unknown=${result.unknownSentences} notes=${result.notes}")
      return result.filesChanged
    } finally {
      work.deleteRecursively()
    }
  }

  /** Resolves [relative] inside [root], reusing existing files/folders whatever their letter case. */
  private fun resolveCaseInsensitive(root: File, relative: String, cache: MutableMap<File, Map<String, String>>): File {
    var dir = root
    val parts = relative.split('/').filter { it.isNotEmpty() && it != "." }
    for (part in parts) {
      val children = cache.getOrPut(dir) {
        (dir.list() ?: emptyArray()).associateBy { it.lowercase() }
      }
      val existing = children[part.lowercase()]
      val next = File(dir, existing ?: part)
      if (existing == null && dir.isDirectory) cache.remove(dir)
      dir = next
    }
    return dir
  }

  /**
   * Copies error logs written by a game (e.g. Essentials' traceback.log or
   * errorlog.txt) to Android/data/<package>/files/logs/<game folder>/, which
   * can be read over USB, unlike the app's internal storage in release builds.
   */
  private fun publishLogs(game: File) {
    try {
      val external = context.getExternalFilesDir(null) ?: return
      val sources = listOf(game, MainActivity.saveDirFor(context, game.absolutePath))
        .flatMap { it.listFiles()?.toList() ?: emptyList() }
        .filter { f ->
          f.isFile && f.length() < 4L * 1024 * 1024 &&
            (f.extension.equals("log", true) || f.name.lowercase().startsWith("errorlog"))
        }
      if (sources.isEmpty()) return
      val out = File(File(external, "logs"), game.name).apply { mkdirs() }
      for (src in sources) {
        val dest = File(out, src.name)
        if (!dest.exists() || dest.lastModified() < src.lastModified()) {
          src.copyTo(dest, overwrite = true)
          dest.setLastModified(src.lastModified())
        }
      }
    } catch (e: Exception) {
      // Logs are a debugging aid only.
    }
  }

  private fun metaFile(game: File) = File(game, "retrodex.json")

  private fun readMeta(game: File): JSONObject = try {
    JSONObject(metaFile(game).readText())
  } catch (e: Exception) {
    JSONObject()
  }

  private fun writeMeta(game: File, update: (JSONObject) -> Unit) {
    val meta = readMeta(game)
    update(meta)
    metaFile(game).writeText(meta.toString(2))
  }

  /**
   * Android fixes applied after every import or patch. Windows-only code is
   * handled at run time by the preloaded Win32API emulation; here only the
   * plugin updater is turned off (it would try to download updates).
   */
  private fun prepareForAndroid(game: File) {
    GameNames.adopt(game)
    game.walkTopDown().maxDepth(3)
      .filter { it.isFile && it.nameWithoutExtension.equals("pu_config", true) && it.length() < 256 * 1024 }
      .forEach { cfg ->
        try {
          val text = cfg.readText(Charsets.UTF_8)
          val fixed = text
            .replace(Regex("(?m)^(\\s*VERSION_PASTEBIN\\s*=).*$"), "$1")
            .replace(Regex("(?m)^(\\s*FORCE_VERSION_CHECK\\s*=).*$"), "$1false")
          if (fixed != text) cfg.writeText(fixed, Charsets.UTF_8)
        } catch (e: Exception) {
          // Not a text file we understand: leave it alone.
        }
      }
  }

  // ---------------------------------------------------------------------------
  // GBA / GB / DS games (ROMs run by HandheldActivity)
  // ---------------------------------------------------------------------------

  private fun isHandheldGame(dir: File): Boolean = InstalledGames.isHandheld(dir)

  /** An RPG Maker game (Game.ini) or a GBA/DS game (retrodex.json with a system). */
  private fun isGameDir(dir: File) = File(dir, "Game.ini").isFile || isHandheldGame(dir)

  private var gameWatch: GameWatch? = null

  /** Fingerprints already computed (path -> what they were computed from, result). */
  private val fingerprints = java.util.concurrent.ConcurrentHashMap<String, Pair<String, String>>()

  private fun cloudSaves(game: File): CloudSaves {
    if (!isGameDir(game)) throw IllegalArgumentException("Not a game: $game")
    return GameSaves.of(context, game)
  }

  /** Runs [install], which puts files over an installed game, without touching the player's saves. */
  private fun <T> keepingSaves(game: File?, install: () -> T): T {
    val beside = game?.takeIf { isGameDir(it) }?.let { cloudSaves(it).protect() } ?: return install()
    return try {
      install()
    } finally {
      cloudSaves(game).installed(beside)
      CloudSaves.giveBack(beside)
    }
  }

  /**
   * [game] is another version of one that stays installed (same folder name
   * inside, and same title if that is just "Game"): its saves are offered as
   * a safety copy.
   */
  private fun offerSavesOfOtherVersion(game: File) = try {
    val any = !game.name.equals("Game", true)
    val title = readTitle(File(game, "Game.ini"))
    InstalledGames.all(context)
      .filter { it.canonicalFile != game.canonicalFile && it.name == game.name && !isHandheldGame(it) && (any || readTitle(File(it, "Game.ini")) == title) }
      .map { cloudSaves(it).list() }
      .filter { it.isNotEmpty() }
      .maxByOrNull { saves -> saves.values.maxOf { it.lastModified() } }
      ?.let { cloudSaves(game).offer(it) }
  } catch (e: Exception) {
    // The game is installed all the same, and the other one keeps its saves.
    android.util.Log.w("Retrodex", "Saves of the other version not offered", e)
  }

  /** What titles.ts names a GBA/GB/DS game from. */
  private fun romFacts(game: File, system: String, meta: JSONObject): Map<String, String> {
    val code = try {
      Handheld.checkHeader(File(game, meta.optString("rom")), system)?.code
    } catch (e: IOException) {
      null // the ROM is missing or being replaced
    }
    return listOf("romCrc", "romTitle", "source", "patchName", "patchSource")
      .filter { meta.optString(it).isNotEmpty() }.associateWith { meta.optString(it) } +
      listOf("renamed", "described").filter { meta.optBoolean(it) }.associateWith { "1" } +
      (code?.let { mapOf("headerCode" to it) } ?: emptyMap()) +
      (Cheats.of(game).on().takeIf { it > 0 }?.let { mapOf("cheatsOn" to "$it") } ?: emptyMap())
  }

  /** Changes with the game and its patch: what was found for another key is looked for again. */
  private fun versionBase(meta: JSONObject) =
    listOf(meta.optLong("importedAt"), meta.optLong("patchedAt"), meta.optString("patchName")).joinToString("|")

  /** Lines of the patch's own papers, unless they are of an older patch. */
  private fun patchTexts(meta: JSONObject): List<String>? {
    val kept = meta.optJSONObject("versionTexts") ?: return null
    if (kept.optString("of") != versionBase(meta)) return null
    val lines = kept.optJSONArray("lines") ?: return null
    return (0 until lines.length()).map { lines.optString(it) }
  }

  private fun versionKey(meta: JSONObject) = versionBase(meta) + "|" + (patchTexts(meta)?.size ?: "-")

  /** What versions.ts needs to say which version of the game and of the patch this is. */
  private fun versionFacts(game: File): Map<String, Any?> {
    if (!isGameDir(game)) throw IllegalArgumentException("Not a game: $game")
    val meta = readMeta(game)
    fun text(key: String) = meta.optString(key).ifEmpty { null }
    val rom = isHandheldGame(game)
    return mapOf(
      "system" to (if (rom) meta.optString("system") else "rgss"),
      "code" to (if (rom) emptyList() else VersionFacts.code(game)),
      "texts" to (if (rom) emptyList() else VersionFacts.texts(game)),
      "patchTexts" to (patchTexts(meta) ?: emptyList<String>()),
      "rom" to (if (rom && meta.optString("system") == "gba") VersionFacts.rom(File(game, meta.optString("rom"))) else emptyList()),
      "iniTitle" to (if (rom) null else readTitle(File(game, "Game.ini"))),
      "source" to text("source"),
      "folder" to game.name,
      "patchName" to text("patchName"),
      "patchSource" to text("patchSource"),
      "patchLanguage" to text("patchLanguage")
    )
  }

  private fun gameInfo(game: File): Map<String, String?> {
    if (!isGameDir(game)) throw IllegalArgumentException("Not a game: $game")
    val meta = readMeta(game)
    fun text(key: String) = meta.optString(key).ifEmpty { null }
    val rom = isHandheldGame(game)
    val fp = if (rom) {
      text("romCrc") ?: String.format("%08X", RomPatch.crc32(File(game, meta.optString("rom"))))
    } else {
      val stamp = GameFingerprint.stamp(game)
      fingerprints[game.path]?.takeIf { it.first == stamp }?.second
        ?: GameFingerprint.of(game).also { fingerprints[game.path] = stamp to it }
    }
    return mapOf(
      "fp" to fp,
      "system" to (if (rom) meta.optString("system") else "rgss"),
      "iniTitle" to (if (rom) null else readTitle(File(game, "Game.ini"))),
      "source" to text("source"),
      "patchName" to text("patchName"),
      "patchLanguage" to text("patchLanguage"),
      "romCode" to (if (rom) text("romCode") else null),
      "romTitle" to (if (rom) text("romTitle") else null)
    )
  }

  /**
   * Exports the cartridge save of a GBA/DS game as "<title>.sav", the name
   * mGBA, melonDS and most emulators on PC look for next to the ROM.
   */
  private fun exportCartridgeSave(game: File, tree: Uri): List<String> {
    val sram = File(MainActivity.saveDirFor(context, game.absolutePath), HandheldActivity.SRAM_FILE)
    if (!sram.isFile || sram.length() == 0L) return emptyList()
    val title = readMeta(game).optString("title", game.name)
    val name = title.replace(Regex("[\\\\/:*?\"<>|]"), "").trim().ifEmpty { "game" } + ".sav"
    return if (SaveTransfer.exportAs(context, tree, sram, name)) listOf(name) else emptyList()
  }

  /**
   * Imports one cartridge save made by another emulator into a GBA/DS game
   * (which files are one: Handheld.cartridgeSave). The previous save is kept
   * among the safety copies.
   * Returns (imported names, skipped names).
   */
  private fun importCartridgeSave(game: File, uris: List<Uri>): Pair<List<String>, List<String>> {
    val imported = mutableListOf<String>()
    val skipped = mutableListOf<String>()
    for (uri in uris) {
      val name = SaveTransfer.displayName(context, uri) ?: uri.lastPathSegment ?: "?"
      // One game has one cartridge save: take the first valid file only.
      if (imported.isNotEmpty()) {
        skipped.add(name)
        continue
      }
      val data = try {
        context.contentResolver.openInputStream(uri)?.use { Handheld.readAtMost(it, Handheld.MAX_SAVE_BYTES + 1) }
          ?.takeIf { it.size <= Handheld.MAX_SAVE_BYTES }
          ?.let { Handheld.cartridgeSave(name, it) }
      } catch (e: Exception) {
        null
      }
      if (data == null) {
        skipped.add(name)
        continue
      }
      cloudSaves(game).replace(mapOf(HandheldActivity.SRAM_FILE to data))
      imported.add(name)
    }
    return imported to skipped
  }


  private fun isZip(uri: Uri) = Handheld.looksLikeZip(Handheld.readHead(context.contentResolver, uri, 4))

  /**
   * What a picked file holds when it is a ROM or a ROM hack patch (raw, or in
   * a zip); null for anything else, which the RPG Maker checks then read.
   */
  private fun handheldInspect(uriString: String, name: String): Map<String, Any?>? {
    val uri = sourceFor(uriString)
    val inner = prepared[uriString]?.inner
    if (isZip(uri)) {
      val entries = zipErrors { zipEntries(uri) }
      val pairs = entries.map { it.name to it.size }
      Handheld.romEntry(pairs)?.let { (n, size) ->
        return mapOf("kind" to "rom", "system" to Handheld.systemOf(n), "files" to entries.size,
          "bytes" to size.toDouble(), "inner" to inner, "title" to Handheld.titleFromName(n))
      }
      Handheld.patchEntry(pairs)?.let { (n, size) ->
        return mapOf("kind" to "rompatch", "files" to entries.size, "bytes" to size.toDouble(),
          "inner" to inner, "title" to Handheld.titleFromName(n))
      }
      return null
    }
    val display = inner ?: name
    Handheld.systemOf(display)?.let { system ->
      return mapOf("kind" to "rom", "system" to system, "files" to 1, "bytes" to 0.0, "inner" to inner,
        "title" to Handheld.titleFromName(display))
    }
    val head = Handheld.readHead(context.contentResolver, uri, 8)
    if (Handheld.isPatchName(display) || RomPatch.detect(head) != null) {
      return mapOf("kind" to "rompatch", "files" to 1, "bytes" to 0.0, "inner" to inner,
        "title" to Handheld.titleFromName(display))
    }
    // Not a zip and not something Retrodex knows.
    return mapOf("kind" to "files", "files" to 1, "bytes" to 0.0, "inner" to inner)
  }

  /** (zip entry or null for a raw file, ROM file name) when [uri] holds a ROM. */
  private fun handheldRomSource(uri: Uri, name: String): Pair<String?, String>? {
    if (isZip(uri)) {
      val entry = Handheld.romEntry(zipErrors { zipEntries(uri) }.map { it.name to it.size }) ?: return null
      return entry.first to entry.first.substringAfterLast('/')
    }
    return if (Handheld.systemOf(name) != null) null to name else null
  }

  /** Copies a ROM into a new game folder; resolves with its path. */
  private fun importRom(uri: Uri, key: String, entry: String?, romName: String, size: Long): String {
    val system = Handheld.systemOf(romName) ?: throw CodedException("ERR_NOT_A_GAME", "Not a ROM: $romName", null)
    val title = Handheld.titleFromName(romName)
    val base = title.replace(Regex("[^A-Za-z0-9 ._-]"), "_").trim().ifEmpty { "game" }
    var dest = File(importedGamesDir(), base)
    var n = 2
    while (dest.exists()) dest = File(importedGamesDir(), "$base $n").also { n++ }
    val ext = if (system == "gb") "gb" else system
    val rom = File(dest, "game.$ext")
    try {
      val crc = zipErrors {
        Handheld.openSource(context.contentResolver, uri, entry) { input ->
          Handheld.copy(input, rom) { done ->
            sendEvent("onExtractProgress", mapOf("path" to key, "done" to done.toDouble(), "total" to size.toDouble()))
          }
        }
      }
      val header = Handheld.checkHeader(rom, system)
        ?: throw CodedException("ERR_NOT_A_ROM", "$romName is not a valid $system ROM", null)
      if (system == "nds") Handheld.writeNdsIcon(rom, File(dest, "cover.png"))
      writeMeta(dest) {
        Handheld.romLanguage(rom, system)?.let { l -> it.put("patchLanguage", l) }
        it.put("system", system).put("rom", rom.name).put("title", Handheld.romTitle(romName, header.code))
          .put("romTitle", header.title).put("romCode", header.code)
          .put("romCrc", String.format("%08X", crc)).put("source", romName)
          .put("importedAt", System.currentTimeMillis())
      }
    } catch (e: Exception) {
      dest.deleteRecursively()
      throw e
    }
    return dest.absolutePath
  }

  /**
   * Applies a ROM hack patch (IPS/UPS/BPS) to an imported ROM. UPS and BPS
   * patches name the ROM they need: another one is refused with
   * ERR_ROM_WRONG (or ERR_ROM_ALREADY_PATCHED, ERR_ROM_ENCRYPTED), and the game is left as it was.
   */
  private fun applyRomPatch(uri: Uri, key: String, name: String, pickedName: String, game: File): Int {
    val meta = readMeta(game)
    val system = meta.optString("system")
    val rom = File(game, meta.optString("rom"))
    if (!rom.isFile) throw IOException("ROM missing in $game")
    val entry = if (isZip(uri)) {
      Handheld.patchEntry(zipErrors { zipEntries(uri) }.map { it.name to it.size })?.first
        ?: throw CodedException("ERR_NOT_A_PATCH", "No ROM patch in $name", null)
    } else {
      null
    }
    val head = zipErrors { Handheld.openSource(context.contentResolver, uri, entry) { Handheld.readAtMost(it, 8) } }
    val format = RomPatch.detect(head) ?: throw CodedException("ERR_NOT_A_PATCH", "Unknown patch format: $name", null)
    val out = File(game, rom.name + ".patched")
    if (format == RomPatch.Format.VCDIFF) {
      if (!XDelta.available) throw CodedException("ERR_PATCH_XDELTA", "xdelta library missing", null)
      // xdelta patches of DS games can be large: copied to a file, never held in memory.
      val patchFile = File(importCacheDir(), "patch-${System.nanoTime()}.xdelta")
      try {
        zipErrors {
          Handheld.openSource(context.contentResolver, uri, entry) { input ->
            patchFile.outputStream().use { input.copyTo(it, 256 * 1024) }
          }
        }
        XDelta.apply(rom, patchFile, out)
      } catch (e: XDelta.WrongRomException) {
        throw CodedException(if (Handheld.isEncrypted(rom, system)) "ERR_ROM_ENCRYPTED" else "ERR_ROM_WRONG", e.message, e)
      } catch (e: XDelta.BadPatchException) {
        throw CodedException("ERR_PATCH_DAMAGED", e.message, e)
      } finally {
        patchFile.delete()
      }
    } else {
      val patch = zipErrors { Handheld.openSource(context.contentResolver, uri, entry) { it.readBytes() } }
      try {
        RomPatch.apply(rom, patch, out)
      } catch (e: RomPatch.WrongRomException) {
        val code = when {
          e.alreadyPatched -> "ERR_ROM_ALREADY_PATCHED"
          Handheld.isEncrypted(rom, system) -> "ERR_ROM_ENCRYPTED"
          else -> "ERR_ROM_WRONG"
        }
        throw CodedException(code, e.message, e)
      } catch (e: RomPatch.BadPatchException) {
        throw CodedException("ERR_PATCH_DAMAGED", e.message, e)
      }
    }
    if (Handheld.checkHeader(out, system) == null) {
      out.delete()
      throw CodedException("ERR_PATCH_DAMAGED", "The patched file is not a $system ROM", null)
    }
    if (!rom.delete() || !out.renameTo(rom)) throw IOException("Could not replace $rom")
    sendEvent("onExtractProgress", mapOf("path" to key, "done" to 1.0, "total" to 1.0))
    if (system == "nds") Handheld.writeNdsIcon(rom, File(game, "cover.png"))
    val patchFile = (entry ?: name).substringAfterLast('/')
    writeMeta(game) {
      // The hack's name, unless the player already renamed the game.
      if (!it.optBoolean("renamed")) it.put("title", Handheld.titleFromName(patchFile))
      Handheld.romLanguage(rom, system)?.let { l -> it.put("patchLanguage", l) } ?: it.remove("patchLanguage")
      it.put("patchName", patchFile).put("patchSource", pickedName).put("patchFormat", format.name)
        .put("romCrc", String.format("%08X", RomPatch.crc32(rom)))
        .put("patchedAt", System.currentTimeMillis())
    }
    return 1
  }

  private fun applyPatch(uriString: String, pickedName: String, pickedSize: Double, gamePath: String): Int {
    val ready = prepared[uriString]
    val uri = sourceFor(uriString)
    val size = ready?.size?.toDouble() ?: pickedSize
    val name = ready?.inner ?: pickedName
    val game = File(gamePath).canonicalFile
    if (Handheld.isRomSystem(readMeta(game).optString("system", null))) {
      return applyRomPatch(uri, uriString, name, pickedName, game)
    }
    if (!File(game, "Game.ini").isFile) throw IllegalArgumentException("Game.ini not found in $gamePath")
    val names = zipErrors { zipEntries(uri) }.map { it.name }
    AdaptivePatch.dataPrefix(names)?.let { prefix ->
      return applyAdaptivePatch(uri, uriString, name, size, game, names, prefix)
    }
    if (classify(names) == "installer") {
      throw CodedException("ERR_PATCH_INSTALLER", "The patch is a Windows installer", null)
    }
    val own = ownPatchFolder(names)
    val prefix = own ?: patchRoot(names, game)
    val cache = mutableMapOf<File, Map<String, String>>()
    var written = 0
    for (charset in charsetsFor(uri)) {
      try {
        val raw = context.contentResolver.openInputStream(uri) ?: throw IOException("Cannot open the file")
        val counting = CountingStream(raw.buffered(1024 * 1024))
        ZipInputStream(counting, charset).use { zip ->
          val buffer = ByteArray(256 * 1024)
          var lastReport = 0L
          written = 0
          while (true) {
            val entry = zip.nextEntry ?: break
            val entryName = zipName(entry, charset)
            if (entry.isDirectory || !entryName.startsWith(prefix)) continue
            val relative = entryName.removePrefix(prefix)
            if (relative.isEmpty()) continue
            // Not the installer and its papers.
            if (own != null && !relative.startsWith("patch/", ignoreCase = true)) continue
            val out = resolveCaseInsensitive(game, relative, cache).canonicalFile
            if (!out.path.startsWith(game.path + File.separator)) {
              throw IOException("Invalid path in archive: $entryName")
            }
            out.parentFile?.mkdirs()
            out.outputStream().use { output ->
              while (true) {
                val n = zip.read(buffer)
                if (n < 0) break
                output.write(buffer, 0, n)
              }
            }
            written++
            if (counting.count - lastReport > 4L * 1024 * 1024) {
              lastReport = counting.count
              sendEvent("onExtractProgress", mapOf("path" to uriString, "done" to counting.count.toDouble(), "total" to size, "files" to written))
            }
          }
        }
        break
      } catch (e: IllegalArgumentException) {
        continue
      } catch (e: org.apache.commons.compress.archivers.zip.UnsupportedZipFeatureException) {
        // Password-protected zips and rare methods (PPMd, AES…).
        throw unsupportedZip(e)
      } catch (e: java.util.zip.ZipException) {
        throw CodedException("ERR_ZIP_INCOMPLETE", e.message ?: "Damaged zip", e)
      } catch (e: java.io.EOFException) {
        throw CodedException("ERR_ZIP_INCOMPLETE", e.message ?: "Truncated zip", e)
      } catch (e: IOException) {
        // Commons Compress reports a cut-off zip as "Truncated ZIP file".
        if (e.message?.contains("Truncated", ignoreCase = true) == true) {
          throw CodedException("ERR_ZIP_INCOMPLETE", e.message ?: "Truncated zip", e)
        }
        throw e
      }
    }
    prepareForAndroid(game)
    writeMeta(game) { meta ->
      meta.put("patchName", name).put("patchFiles", written).put("patchedAt", System.currentTimeMillis())
      guessLanguage("$pickedName $name", names)?.let { meta.put("patchLanguage", it) } ?: meta.remove("patchLanguage")
      (guessAuthor(name) ?: guessAuthor(pickedName))?.let { meta.put("patchAuthor", it) } ?: meta.remove("patchAuthor")
    }
    return written
  }

  override fun definition() = ModuleDefinition {
    Name("RetrodexEngine")

    Events("onExtractProgress", "onPlayUpdate", "onSavesChanged", "onLoginReturn", "onNotification")

    OnCreate {
      LoginReturnActivity.listener = { sendEvent("onLoginReturn", mapOf<String, Any>()) }
      Notifications.onArrived = { what -> sendEvent("onNotification", mapOf("what" to what)) }
      // Copies left by an import that did not finish (the app was closed).
      try {
        appContext.reactContext?.let {
          File(it.noBackupFilesDir, "import").deleteRecursively()
          // Where they were up to 0.2.28.
          File(it.cacheDir, "import").deleteRecursively()
        }
      } catch (e: Exception) {
        // Only a cache.
      }
    }

    // Opens the system file picker for a .zip; resolves with {uri, name, size} or null.
    /** The look of the subtitles, the same page as inside the games; answers whether they are on for this one. */
    AsyncFunction("subtitlesMenu") { from: String, to: String, on: Boolean, lookOnly: Boolean, promise: Promise ->
      val activity = appContext.currentActivity ?: throw Exceptions.MissingActivity()
      activity.runOnUiThread { com.mkxpz.SubtitlesMenu.open(activity, from, to, on, lookOnly) { now -> promise.resolve(now) } }
    }

    AsyncFunction("pickZip") { promise: Promise ->
      if (pendingPick != null) {
        promise.reject("ERR_PICK_PENDING", "A file picker is already open", null)
        return@AsyncFunction
      }
      val activity = appContext.currentActivity ?: throw Exceptions.MissingActivity()
      val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
        .addCategory(Intent.CATEGORY_OPENABLE)
        // No MIME filter: phones label .rar/.7z (and ROMs, patches) in many
        // different ways and greyed them out. What a file is comes from its
        // first bytes (NativeArchive.kindOf, Handheld) after it is picked.
        .setType("*/*")
      pendingPick = promise
      activity.startActivityForResult(intent, PICK_ZIP_REQUEST)
    }

    Function("canManageSaves") { true }

    // --- Cloud saves (src/cloud) ---------------------------------------------
    Function("canSyncSaves") { true }

    // Which game and version this is: { fp, system, iniTitle, source, ... }.
    AsyncFunction("gameInfo") { gamePath: String -> gameInfo(File(gamePath)) }

    // The player's saves: [{ name, size, mtime, sha }].
    AsyncFunction("listSaves") { gamePath: String ->
      cloudSaves(File(gamePath)).list().map { (name, f) ->
        mapOf(
          "name" to name,
          "size" to f.length().toDouble(),
          "mtime" to f.lastModified().toDouble(),
          "sha" to CloudSaves.sha256(f)
        )
      }
    }

    // Where the engine keeps the saves and the settings of a game (src/lib/spare-sound).
    Function("saveFolder") { gamePath: String -> MainActivity.saveDirFor(context, gamePath).absolutePath }

    // One save, base64.
    AsyncFunction("readSave") { gamePath: String, name: String ->
      val file = cloudSaves(File(gamePath)).list()[name] ?: throw IOException("Save not found: $name")
      android.util.Base64.encodeToString(file.readBytes(), android.util.Base64.NO_WRAP)
    }

    // Puts [{ name, sha, data (base64) }] in place of the current saves; the
    // old ones are copied to files/save-backups/ first.
    AsyncFunction("replaceSaves") { gamePath: String, files: List<Map<String, String>> ->
      val content = LinkedHashMap<String, ByteArray>()
      for (f in files) {
        val data = android.util.Base64.decode(f["data"] ?: "", android.util.Base64.DEFAULT)
        val sha = GameFingerprint.hex(GameFingerprint.sha256().digest(data))
        if (sha != f["sha"]) throw IOException("Damaged download: ${f["name"]}")
        content[f["name"] ?: ""] = data
      }
      cloudSaves(File(gamePath)).replace(content)
    }

    // The safety copies kept on this device, newest first: [{ id, savedAt, names }].
    AsyncFunction("listSaveCopies") { gamePath: String ->
      cloudSaves(File(gamePath)).copies().map { copy ->
        val files = CloudSaves.filesOf(copy)
        mapOf(
          "id" to copy.name,
          "savedAt" to (files.maxOfOrNull { it.lastModified() } ?: 0L).toDouble(),
          "names" to files.map { it.name }
        )
      }
    }

    AsyncFunction("restoreSaveCopy") { gamePath: String, id: String -> cloudSaves(File(gamePath)).restore(id) }

    // While a game runs, "onSavesChanged" { path } when it writes a save.
    // An empty path stops looking.
    Function("watchSaves") { gamePath: String ->
      if (gamePath.isEmpty()) gameWatch?.stop()
      else {
        val watch = gameWatch ?: GameWatch(context) { sendEvent("onSavesChanged", mapOf("path" to it)) }
        gameWatch = watch
        watch.start(gamePath, cloudSaves(File(gamePath)))
      }
    }

    // The address the browser came back with after the sign-in, once.
    Function("takeLoginReturn") { LoginReturnActivity.take() }

    // Copies the player's saves into a folder chosen by the user. Resolves with
    // { exported: names }, or null if the picker was cancelled.
    AsyncFunction("exportSaves") { gamePath: String, promise: Promise ->
      startSavesPicker(promise, gamePath, EXPORT_SAVES_REQUEST, Intent(Intent.ACTION_OPEN_DOCUMENT_TREE))
    }

    // Copies save files chosen by the user (e.g. Game.rxdata from a PC) into
    // the game. Resolves with { imported, skipped } names, or null if cancelled.
    AsyncFunction("importSaves") { gamePath: String, promise: Promise ->
      val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
        .addCategory(Intent.CATEGORY_OPENABLE)
        .setType("*/*")
        .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
      startSavesPicker(promise, gamePath, IMPORT_SAVES_REQUEST, intent)
    }

    // Android gives the picker's answer before the app is in front again. One
    // still waiting here was lost (the picker was closed by the system):
    // nothing was chosen, and the next tap opens a picker again.
    OnActivityEntersForeground {
      pendingPick?.resolve(null)
      pendingPick = null
      pendingCover?.first?.resolve(null)
      pendingCover = null
      pendingSaves?.first?.resolve(null)
      pendingSaves = null
    }

    OnActivityResult { _, payload ->
      if (payload.requestCode == PICK_COVER_REQUEST) {
        val (promise, gamePath) = pendingCover ?: return@OnActivityResult
        pendingCover = null
        val uri = payload.data?.data
        if (payload.resultCode != Activity.RESULT_OK || uri == null) {
          promise.resolve(null)
          return@OnActivityResult
        }
        try {
          val game = File(gamePath)
          val type = context.contentResolver.getType(uri) ?: "image/png"
          val ext = type.substringAfter('/').let { if (it == "jpeg") "jpg" else it }
          storeArt(game, "custom", ext, null) { out ->
            val input = context.contentResolver.openInputStream(uri) ?: throw IOException("Cannot read the picture")
            input.use { i -> out.outputStream().use { i.copyTo(it) } }
          }
          promise.resolve(artFile(game, "custom")?.absolutePath)
        } catch (e: Exception) {
          promise.reject("ERR_COVER", e.message ?: "Could not save the picture", e)
        }
        return@OnActivityResult
      }
      if (payload.requestCode == EXPORT_SAVES_REQUEST || payload.requestCode == IMPORT_SAVES_REQUEST) {
        val (promise, gamePath) = pendingSaves ?: return@OnActivityResult
        pendingSaves = null
        val game = File(gamePath)
        val data = payload.data
        try {
          if (payload.requestCode == EXPORT_SAVES_REQUEST) {
            val tree = data?.data
            if (payload.resultCode != Activity.RESULT_OK || tree == null) {
              promise.resolve(null)
            } else if (isHandheldGame(game)) {
              promise.resolve(mapOf("exported" to exportCartridgeSave(game, tree)))
            } else {
              val saves = cloudSaves(game).list().values.toList()
              promise.resolve(mapOf("exported" to SaveTransfer.exportFiles(context, tree, saves)))
            }
          } else {
            val uris = mutableListOf<Uri>()
            data?.clipData?.let { clip -> for (i in 0 until clip.itemCount) uris.add(clip.getItemAt(i).uri) }
            if (uris.isEmpty()) data?.data?.let { uris.add(it) }
            if (payload.resultCode != Activity.RESULT_OK || uris.isEmpty()) {
              promise.resolve(null)
            } else if (isHandheldGame(game)) {
              val result = importCartridgeSave(game, uris)
              promise.resolve(mapOf("imported" to result.first, "skipped" to result.second))
            } else {
              val result = SaveTransfer.importUserSaves(context, uris, game)
              promise.resolve(mapOf("imported" to result.imported, "skipped" to result.skipped))
            }
          }
        } catch (e: Exception) {
          promise.reject("ERR_SAVES", e.message ?: "Save transfer failed", e)
        }
        return@OnActivityResult
      }
      if (payload.requestCode != PICK_ZIP_REQUEST) return@OnActivityResult
      val promise = pendingPick ?: return@OnActivityResult
      pendingPick = null
      val uri = payload.data?.data
      if (payload.resultCode != Activity.RESULT_OK || uri == null) {
        promise.resolve(null)
        return@OnActivityResult
      }
      var name = "game.zip"
      var size = 0L
      context.contentResolver.query(uri, null, null, null, null)?.use { c ->
        if (c.moveToFirst()) {
          val n = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
          val sz = c.getColumnIndex(OpenableColumns.SIZE)
          if (n >= 0) name = c.getString(n) ?: name
          if (sz >= 0 && !c.isNull(sz)) size = c.getLong(sz)
        }
      }
      promise.resolve(mapOf("uri" to uri.toString(), "name" to name, "size" to size.toDouble()))
    }

    // Extracts a picked zip into games/<zip name>/; resolves with the game folder path.
    AsyncFunction("importZip") { uriString: String, pickedName: String, pickedSize: Double ->
      // Those of before keep their saves, whatever the new one is called.
      saveFolders().settle()
      val ready = prepared[uriString]
      val uri = sourceFor(uriString)
      val size = ready?.size?.toDouble() ?: pickedSize
      // A zip found inside the picked one names the game better than its wrapper.
      val name = ready?.inner ?: pickedName
      handheldRomSource(uri, name)?.let { (entry, romName) ->
        return@AsyncFunction importRom(uri, uriString, entry, romName, size.toLong())
      }
      val folderName = name.substringBeforeLast('.').replace(Regex("[^A-Za-z0-9 ._-]"), "_").trim().ifEmpty { "game" }
      val dest = File(importedGamesDir(), folderName)
      val existed = dest.exists()
      val installed = if (existed) findGameFolder(dest) else null
      try {
        keepingSaves(installed) {
          zipErrors {
            val charsets = charsetsFor(uri)
            try {
              extractZipStream(uri, dest, charsets[0], size.toLong(), uriString)
            } catch (e: IllegalArgumentException) {
              if (charsets.size == 1) throw IOException("Cannot read the file names", e)
              extractZipStream(uri, dest, charsets[1], size.toLong(), uriString)
            }
          }
        }
      } catch (e: Exception) {
        // Don't leave half a game behind (only if this import created it).
        if (!existed) dest.deleteRecursively()
        throw e
      }
      val game = findGameFolder(dest) ?: run {
        if (!existed) dest.deleteRecursively()
        throw CodedException("ERR_NOT_A_GAME", "Game.ini not found in the archive", null)
      }
      prepareForAndroid(game)
      writeMeta(game) { meta ->
        // Imported again over a patched one: the patch is gone.
        meta.keys().asSequence().filter { it.startsWith("patch") }.toList().forEach { meta.remove(it) }
        meta.put("source", name).put("importedAt", System.currentTimeMillis())
      }
      if (installed == null) {
        cloudSaves(game).installed(emptyMap())
        if (saveFolders().isOwn(game)) cloudSaves(game).shelve()
        offerSavesOfOtherVersion(game)
      }
      game.absolutePath
    }

    // Makes a picked zip ready to read: a file in the cloud is copied to the
    // phone once, and a zip that only wraps other zips is opened to the one
    // holding the game (or the patch, for want = "patch"), up to 3 levels.
    // Progress goes through onExtractProgress (path = uri, phase =
    // "download" or "unpack"). Resolves with { inner, size, copied }.
    AsyncFunction("prepareZip") { uriString: String, size: Double, want: String ->
      releasePrepared(uriString)
      val files = mutableListOf<File>()
      try {
        var uri = Uri.parse(uriString)
        var length = size.toLong()
        var copied = false
        if (!isLocal(uri)) {
          val copy = newCacheFile().also { files.add(it) }
          copyToCache(uri, uriString, length, copy)
          uri = Uri.fromFile(copy)
          length = copy.length()
          copied = true
        }
        var inner: String? = null
        // A .rar or .7z becomes a zip in the cache first (and so does one
        // found inside a wrapper zip, at the next level).
        fun unpackOther() {
          val out = newCacheFile()
          try {
            if (!unpackArchive(uri, out, uriString)) return
          } catch (e: Exception) {
            out.delete()
            throw e
          }
          files.add(out)
          uri = Uri.fromFile(out)
          length = out.length()
        }
        for (level in 0 until 3) {
          unpackOther()
          // Zips with LZMA or XZ entries can only be read with random
          // access: rewrite them once as a plain zip.
          if (Handheld.looksLikeZip(Handheld.readHead(context.contentResolver, uri, 4))) {
            val out = newCacheFile()
            if (zipErrors { repackZip(uri, out, uriString) }) {
              files.add(out)
              uri = Uri.fromFile(out)
              length = out.length()
            }
          }
          // A ROM or a patch picked as a plain file: nothing to open.
          if (!Handheld.looksLikeZip(Handheld.readHead(context.contentResolver, uri, 4))) break
          val entries = zipErrors { zipEntries(uri) }
          if (classify(entries.map { it.name }) != "files") break
          val candidates = innerZips(entries) ?: break
          val out = newCacheFile().also { files.add(it) }
          inner = zipErrors { extractInnerZip(uri, candidates, want, uriString, out) }
          uri = Uri.fromFile(out)
          length = out.length()
        }
        unpackOther()
        if (files.isNotEmpty()) {
          // Only the last copy is read from now on.
          files.dropLast(1).forEach { it.delete() }
          prepared[uriString] = Prepared(uri, length, inner, listOf(files.last()))
        }
        mapOf("inner" to inner, "size" to length.toDouble(), "copied" to copied)
      } catch (e: Exception) {
        files.forEach { it.delete() }
        if (e is SecurityException) throw CodedException("ERR_FILE_ACCESS", e.message ?: "No access to the file", e)
        throw e
      }
    }

    // Deletes the copies made by prepareZip for a picked zip.
    Function("releaseZip") { uriString: String -> releasePrepared(uriString) }

    // Reads only the archive index: what it contains, without extracting.
    AsyncFunction("inspectZip") { uriString: String, name: String ->
      // Its first read (isZip) can be the first access to the picked file: a
      // lost permission must be ERR_FILE_ACCESS there too, not an unexpected error.
      zipErrors { handheldInspect(uriString, name) }?.let { return@AsyncFunction it }
      val names = zipErrors { zipEntries(sourceFor(uriString)) }
      val list = names.map { it.name }
      val inner = prepared[uriString]?.inner
      mapOf(
        "kind" to classify(list),
        "files" to list.size,
        "bytes" to names.sumOf { it.size }.toDouble(),
        "language" to guessLanguage(listOfNotNull(name, inner).joinToString(" "), list),
        "author" to (inner?.let { guessAuthor(it) } ?: guessAuthor(name)),
        "inner" to inner
      )
    }

    // Extracts a translation patch over an installed game, replacing files
    // with the same path whatever their letter case. Resolves with the number
    // of files written.
    AsyncFunction("applyPatch") { uriString: String, pickedName: String, pickedSize: Double, gamePath: String ->
      keepingSaves(File(gamePath).canonicalFile) { applyPatch(uriString, pickedName, pickedSize, gamePath) }
    }

    // Takes the files out of an archive only the game's own program reads
    // (VoidArchive). False when the game has none.
    AsyncFunction("openArchive") { gamePath: String ->
      val game = File(gamePath).canonicalFile
      if (!isGameDir(game)) throw IllegalArgumentException("Not a game: $gamePath")
      if (isHandheldGame(game) || VoidArchive.find(game) == null) return@AsyncFunction false
      try {
        keepingSaves(game) {
          VoidArchive.unpack(game) { done, total ->
            sendEvent("onExtractProgress", mapOf("path" to gamePath, "done" to done.toDouble(), "total" to total.toDouble(), "files" to 0))
          }
        }
      } catch (e: VoidArchive.Stop) {
        throw CodedException(e.code, e.message, e)
      }
    }

    // Changes the name shown in the Library (kept in retrodex.json).
    AsyncFunction("renameGame") { gamePath: String, title: String ->
      val game = File(gamePath)
      if (!game.isDirectory) throw IllegalArgumentException("Not a game: $gamePath")
      val clean = title.trim().take(80)
      writeMeta(game) {
        if (clean.isEmpty()) {
          it.remove("title")
          it.remove("renamed")
        } else {
          it.put("title", clean).put("renamed", true)
        }
      }
    }

    // The player's cheats for a GBA or DS game (src/lib/cheats/core.ts): "" without any.
    AsyncFunction("readCheats") { gamePath: String -> Cheats.read(File(gamePath)) }

    // With [copyFirst] the saves of now become a safety copy before the first
    // cheat goes on: without it nothing changes.
    AsyncFunction("writeCheats") { gamePath: String, text: String, copyFirst: Boolean ->
      val game = File(gamePath)
      if (!isHandheldGame(game)) throw IllegalArgumentException("Not a ROM: $gamePath")
      if (copyFirst) cloudSaves(game).snapshot()
      Cheats.write(game, text)
    }

    // Keeps the name found by titles.ts, never over the player's, and the
    // language of games added by older versions.
    AsyncFunction("describeRom") { gamePath: String, crc: String, title: String ->
      val game = File(gamePath)
      if (!isHandheldGame(game)) throw IllegalArgumentException("Not a ROM: $gamePath")
      val before = readMeta(game)
      val language = before.optString("patchLanguage").ifEmpty { null }
        ?: Handheld.romLanguage(File(game, before.optString("rom")), before.optString("system"))
      // With another checksum a patch arrived meanwhile: it is another game now.
      if (readMeta(game).optString("romCrc") == crc) {
        writeMeta(game) {
          if (!it.optBoolean("renamed") && title.isNotEmpty()) it.put("title", title)
          if (language != null) it.put("patchLanguage", language)
          it.put("described", true)
        }
      }
    }

    // The lines of the game's files that may say its version (versions.ts).
    AsyncFunction("versionFacts") { gamePath: String -> versionFacts(File(gamePath)) }

    // Keeps what versions.ts found, unless the game changed meanwhile.
    AsyncFunction("keepVersions") { gamePath: String, key: String, versions: String ->
      val game = File(gamePath)
      if (!isGameDir(game)) throw IllegalArgumentException("Not a game: $gamePath")
      if (versionKey(readMeta(game)) == key) writeMeta(game) { it.put("versions", versions) }
    }

    // The same lines from the readme and changelog of a picked patch.
    AsyncFunction("patchTexts") { uriString: String ->
      val uri = sourceFor(uriString)
      if (!isZip(uri)) return@AsyncFunction emptyList<String>()
      zipErrors { zipEntries(uri) }
        .filter { e -> !Handheld.isJunk(e.name) && e.name.count { it == '/' } <= 2 && e.size <= VersionFacts.MAX_PAPER && VersionFacts.isPaper(e.name.substringAfterLast('/')) }
        .sortedBy { it.name }.take(VersionFacts.MAX_PAPERS)
        .flatMap { e ->
          val data = zipErrors { Handheld.openSource(context.contentResolver, uri, e.name) { Handheld.readAtMost(it, VersionFacts.MAX_PAPER) } }
          VersionFacts.paperLines(e.name.substringAfterLast('/'), data)
        }
    }

    // Called once the patch is in the game.
    AsyncFunction("keepPatchTexts") { gamePath: String, lines: List<String> ->
      val game = File(gamePath)
      if (!isGameDir(game)) throw IllegalArgumentException("Not a game: $gamePath")
      writeMeta(game) { it.put("versionTexts", JSONObject().put("of", versionBase(it)).put("lines", org.json.JSONArray(lines))) }
    }

    // Installers made with Inno Setup are opened like an archive.
    Function("readsInstallers") { true }

    Function("emulatorsInstalled") {
      val dir = File(context.applicationInfo.nativeLibraryDir)
      listOf("liblibretrodroid.so", "libmgba_libretro.so", "libmelondsds_libretro.so").all { File(dir, it).exists() }
    }

    Function("listArchives") {
      val archives: List<Map<String, Any>> = gamesDir().listFiles()
        ?.filter { it.isFile && it.name.endsWith(".zip", ignoreCase = true) }
        ?.sortedBy { it.name.lowercase() }
        ?.map { mapOf("name" to it.name, "path" to it.absolutePath, "size" to it.length().toDouble()) }
        ?: emptyList()
      archives
    }

    // Extracts games/<name>.zip into games/<name>/ and deletes the zip on success.
    AsyncFunction("extractArchive") { path: String ->
      val zip = File(path)
      if (!zip.isFile) throw IllegalArgumentException("File not found: $path")
      val dest = File(zip.parentFile, zip.name.substringBeforeLast('.'))
      extractZip(zip, dest) { done, total ->
        sendEvent("onExtractProgress", mapOf("path" to path, "done" to done, "total" to total))
      }
      if (!GameNames.adopt(dest)) {
        throw IOException("Game.ini not found in the archive")
      }
      zip.delete()
      dest.absolutePath
    }

    Function("getGamesDirectory") {
      gamesDir().absolutePath
    }

    Function("isEngineInstalled") {
      File(context.applicationInfo.nativeLibraryDir, "libmkxp-z.so").exists()
    }

    Function("listGames") {
      val games: List<Map<String, String>> = InstalledGames.all(context)
        .map { dir ->
          val meta = readMeta(dir)
          val system = meta.optString("system", null)?.takeIf { Handheld.isRomSystem(it) }
          if (system == null) publishLogs(dir)
          val title = meta.optString("title", "").ifEmpty { null }
            ?: (if (system == null) readTitle(File(dir, "Game.ini")) else null)
            ?: dir.name
          val cover = if (system == null) findCover(dir) else File(dir, "cover.png").takeIf { it.isFile }?.absolutePath
          mapOf(
            "folder" to dir.name,
            "path" to dir.absolutePath,
            "title" to title,
            "system" to (system ?: "rgss")
          ) + (cover?.let { mapOf("cover" to it) } ?: emptyMap()) +
            artKinds.mapNotNull { k -> artFile(dir, k)?.let { "${k}Art" to it.absolutePath } }.toMap() +
            readArtInfo(dir).let { info ->
              listOf("heroCredit", "gridCredit").filter { info.optString(it).isNotEmpty() }
                .associateWith { info.optString(it) }
            } +
            mapOf("versionKey" to versionKey(meta)) +
            listOf("patchLanguage", "patchAuthor", "versions")
              .filter { meta.optString(it).isNotEmpty() }
              .associateWith { meta.optString(it) } +
            (if (system != null) romFacts(dir, system, meta) else emptyMap())
        }
      games
    }

    // Deletes an installed game: its top folder inside one of the games folders.
    // Refuses any path outside them.
    AsyncFunction("deleteGame") { path: String ->
      val target = File(path).canonicalFile
      val top = listOf(importedGamesDir(), gamesDir()).map { it.canonicalFile }
        .firstNotNullOfOrNull { root ->
          generateSequence(target) { it.parentFile }.firstOrNull { it.parentFile == root }
        } ?: throw IllegalArgumentException("Not an installed game: $path")
      // The saves become a safety copy: adding the game again offers it.
      val game = (if (isHandheldGame(top)) top else findGameFolder(top)) ?: top
      if (isGameDir(game)) {
        try {
          cloudSaves(game).snapshot()
        } catch (e: IOException) {
          // No space left, maybe the reason for deleting: the pictures go first.
          File(game, "Graphics").deleteRecursively()
          cloudSaves(game).snapshot()
        }
      }
      val saves = MainActivity.saveDirFor(context, game.absolutePath)
      val art = artDir(game)
      val own = saveFolders().isOwn(game)
      // The game first: if that fails its saves stay.
      if (!top.deleteRecursively()) throw IOException("Could not delete $top")
      if (own) {
        saves.deleteRecursively()
        art.deleteRecursively()
      }
    }

    // Records which translation patch a game already contains (language,
    // author), without touching the game files: for games imported with the
    // patch already inside.
    AsyncFunction("setPatchInfo") { gamePath: String, patchName: String, language: String?, author: String? ->
      val game = File(gamePath)
      if (!File(game, "Game.ini").isFile) throw IllegalArgumentException("Game.ini not found in $gamePath")
      writeMeta(game) { meta ->
        meta.put("patchName", patchName)
        if (language.isNullOrEmpty()) meta.remove("patchLanguage") else meta.put("patchLanguage", language)
        if (author.isNullOrEmpty()) meta.remove("patchAuthor") else meta.put("patchAuthor", author)
      }
    }

    Function("canManageArt") { true }

    // Downloads a cover image (e.g. from SteamGridDB) for a game: kind "hero"
    // (wide, for the featured game) or "grid" (for the cartridges).
    AsyncFunction("downloadArt") { gamePath: String, kind: String, url: String, credit: String? ->
      if (kind != "hero" && kind != "grid") throw IllegalArgumentException("Unknown art kind: $kind")
      if (!url.startsWith("https://")) throw IllegalArgumentException("Only https images")
      val game = File(gamePath)
      if (!isGameDir(game)) throw IllegalArgumentException("Game.ini not found in $gamePath")
      val ext = url.substringBefore('?').substringAfterLast('.', "png")
      storeArt(game, kind, ext, credit) { out ->
        val conn = java.net.URL(url).openConnection() as java.net.HttpURLConnection
        conn.connectTimeout = 15000
        conn.readTimeout = 30000
        conn.setRequestProperty("User-Agent", "Retrodex")
        try {
          if (conn.responseCode !in 200..299) throw IOException("HTTP ${conn.responseCode}")
          conn.inputStream.use { input -> out.outputStream().use { input.copyTo(it) } }
        } finally {
          conn.disconnect()
        }
      }
      artFile(game, kind)?.absolutePath
    }

    // Lets the user pick a picture from the phone as the game's cover.
    AsyncFunction("pickCover") { gamePath: String, promise: Promise ->
      if (!isGameDir(File(gamePath))) {
        promise.reject("ERR_NO_GAME", "Game.ini not found in $gamePath", null)
        return@AsyncFunction
      }
      if (pendingCover != null) {
        promise.reject("ERR_PICK_PENDING", "A file picker is already open", null)
        return@AsyncFunction
      }
      val activity = appContext.currentActivity ?: throw Exceptions.MissingActivity()
      val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
        .addCategory(Intent.CATEGORY_OPENABLE)
        .setType("image/*")
      pendingCover = promise to gamePath
      activity.startActivityForResult(intent, PICK_COVER_REQUEST)
    }

    // Removes the art of one kind ("custom", "hero", "grid") or all of it ("all").
    AsyncFunction("clearArt") { gamePath: String, kind: String ->
      val dir = artDir(File(gamePath))
      if (kind == "all") dir.deleteRecursively()
      else dir.listFiles()?.filter { it.name.startsWith("$kind-") }?.forEach { it.delete() }
      Unit
    }

    // Preload script shipped inside the JS bundle (and so updatable with EAS
    // Update). Written atomically; MainActivity prefers it over the copy in
    // the APK assets. An empty string removes it (back to the APK copy).
    Function("setPreload") { source: String ->
      val dir = File(context.filesDir, "retrodex").apply { mkdirs() }
      val out = File(dir, MainActivity.PRELOAD_OTA_NAME)
      if (source.isBlank()) {
        out.delete()
        return@Function
      }
      val bytes = source.toByteArray(Charsets.UTF_8)
      if (out.isFile && out.length() == bytes.size.toLong() && out.readBytes().contentEquals(bytes)) {
        return@Function
      }
      val part = File(dir, MainActivity.PRELOAD_OTA_NAME + ".part")
      part.writeBytes(bytes)
      if (!part.renameTo(out)) {
        part.delete()
        throw java.io.IOException("cannot write $out")
      }
    }

    // --- Players online (src/lib/online-players.ts) -------------------------
    // Session for the engine's "in a game" signals; empty = counter off.
    Function("setOnlineSession") { json: String ->
      val dir = File(context.filesDir, "retrodex").apply { mkdirs() }
      val out = File(dir, com.mkxpz.OnlinePresence.FILE_NAME)
      if (json.isBlank()) {
        out.delete()
        return@Function
      }
      val part = File(dir, com.mkxpz.OnlinePresence.FILE_NAME + ".part")
      part.writeText(json, Charsets.UTF_8)
      if (!part.renameTo(out)) {
        part.delete()
        throw java.io.IOException("cannot write $out")
      }
    }

    // --- Notifications (src/lib/notifications.ts) ---------------------------
    Function("notificationsAvailable") { Notifications.available(context) }

    Function("takeOpenedNotification") { Notifications.takeOpened() }

    // --- App updates (src/lib/app-updates.ts) ------------------------------
    Function("apkUpdatesAllowed") { AppUpdater.isAllowed(context) }

    Function("canInstallApks") { AppUpdater.canInstall(context) }

    Function("openInstallPermission") { AppUpdater.openInstallPermission(context) }

    // Progress goes through onExtractProgress with path = url.
    AsyncFunction("downloadApk") { url: String, size: Double ->
      AppUpdater.download(context, url, size.toLong()) { done, total ->
        sendEvent("onExtractProgress", mapOf("path" to url, "done" to done.toDouble(), "total" to total.toDouble()))
      }
    }

    Function("installApk") { path: String -> AppUpdater.install(context, path) }

    // Google Play in-app updates (Play build). Resolves with null when the
    // app was not installed from the Play Store.
    AsyncFunction("playUpdateCheck") { promise: Promise ->
      PlayUpdater.check(context, { promise.resolve(it) }) { e ->
        promise.reject("ERR_PLAY_UPDATE", e.message ?: "Play update check failed", e)
      }
    }

    // Progress of a flexible update comes as onPlayUpdate events.
    AsyncFunction("startPlayUpdate") { immediate: Boolean, promise: Promise ->
      val activity = appContext.currentActivity ?: throw Exceptions.MissingActivity()
      PlayUpdater.start(
        activity,
        immediate,
        { state -> sendEvent("onPlayUpdate", state) },
        { accepted -> promise.resolve(accepted) },
      ) { e -> promise.reject("ERR_PLAY_UPDATE", e.message ?: "Play update failed", e) }
    }

    Function("completePlayUpdate") { PlayUpdater.complete(context) }

    // --- Error reports (sent by src/lib/error-report.ts) -------------------
    Function("engineTag") { com.mkxpz.BuildConfig.ENGINE_TAG }

    /** Pending reports, oldest first: [{ id, json }]. Also collects crash exits. */
    Function("listErrorReports") {
      com.mkxpz.ErrorReports.collectExits(context)
      val files = com.mkxpz.ErrorReports.dir(context)
        .listFiles { f -> f.name.endsWith(".json") }
        ?.sortedBy { it.name } ?: emptyList()
      files.map { mapOf("id" to it.nameWithoutExtension, "json" to it.readText()) }
    }

    Function("deleteErrorReport") { id: String ->
      if (id.contains('/') || id.contains("..")) throw IllegalArgumentException("bad id")
      File(com.mkxpz.ErrorReports.dir(context), "$id.json").delete()
    }

    Function("saveErrorReport") { json: String ->
      com.mkxpz.ErrorReports.save(context, JSONObject(json))
    }

    // Settings, "Games screen": RPG and GBA games with the phone upright. Said before each launchGame.
    Function("setUpright") { on: Boolean -> upright = on && canStand() }

    // The picture filter of GBA and DS games, also in a game's menu.
    Function("listFilters") { PictureFilter.entries.map { it.id } }
    Function("getFilter") { PictureFilter.chosen(context).id }
    Function("setFilter") { name: String -> PictureFilter.choose(context, PictureFilter.named(name)) }

    // Where the Settings offer it.
    Function("canPlayUpright") { canStand() }

    // Settings: "Button and screen layout" without a game, for "rpg", "gba" or "ds" games.
    // RPG and GBA as "Games screen" says; a DS turns with the phone there too.
    // The language is for iPhone: here the page takes its words from the
    // resources, as it does in a game.
    Function("openPadSetup") { kind: String, upright: Boolean, _: String ->
      val intent = if (kind == "rpg") {
        Intent(context, PadSetupActivity::class.java)
      } else {
        Intent(context, HandheldActivity::class.java)
          .putExtra(HandheldActivity.EXTRA_SETUP, true)
          .putExtra(HandheldActivity.EXTRA_SYSTEM, if (kind == "ds") "nds" else "gba")
      }
      context.startActivity(
        intent.putExtra(HandheldActivity.EXTRA_UPRIGHT, upright && canStand()).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
      )
    }

    Function("launchGame") { path: String ->
      val dir = File(path)
      try {
        // Whatever happens during the game, the saves of before are kept.
        if (isGameDir(dir)) cloudSaves(dir).snapshot()
      } catch (e: IOException) {
        Log.w("Retrodex", "No safety copy of the saves", e)
      }
      if (isHandheldGame(dir)) {
        val meta = readMeta(dir)
        val intent = Intent(context, HandheldActivity::class.java)
          .putExtra(HandheldActivity.EXTRA_GAME_PATH, dir.absolutePath)
          .putExtra(HandheldActivity.EXTRA_SYSTEM, meta.optString("system"))
          .putExtra(HandheldActivity.EXTRA_ROM, File(dir, meta.optString("rom")).absolutePath)
          .putExtra(HandheldActivity.EXTRA_TITLE, meta.optString("title", dir.name))
          .putExtra(HandheldActivity.EXTRA_UPRIGHT, upright)
          .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(intent)
        return@Function
      }
      if (!File(dir, "Game.ini").isFile) {
        throw IllegalArgumentException("Game.ini not found in $path")
      }
      val intent = Intent(context, MainActivity::class.java)
        .putExtra(MainActivity.EXTRA_GAME_PATH, dir.absolutePath)
        .putExtra(MainActivity.EXTRA_UPRIGHT, upright)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
      context.startActivity(intent)
    }
  }

  private fun startSavesPicker(promise: Promise, gamePath: String, request: Int, intent: Intent) {
    if (pendingSaves != null) {
      promise.reject("ERR_PICK_PENDING", "A file picker is already open", null)
      return
    }
    if (!isGameDir(File(gamePath))) {
      promise.reject("ERR_NO_GAME", "Game.ini not found in $gamePath", null)
      return
    }
    val activity = appContext.currentActivity ?: throw Exceptions.MissingActivity()
    pendingSaves = promise to gamePath
    activity.startActivityForResult(intent, request)
  }

  companion object {
    private const val PICK_ZIP_REQUEST = 0x52444558 and 0xFFFF
    private const val EXPORT_SAVES_REQUEST = PICK_ZIP_REQUEST + 1
    private const val IMPORT_SAVES_REQUEST = PICK_ZIP_REQUEST + 2
    private const val PICK_COVER_REQUEST = PICK_ZIP_REQUEST + 3
  }
}
