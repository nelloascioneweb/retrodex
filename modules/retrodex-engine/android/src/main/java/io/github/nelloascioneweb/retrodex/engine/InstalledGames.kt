package io.github.nelloascioneweb.retrodex.engine

import android.content.Context
import org.json.JSONObject
import java.io.File

/** The games on this phone, for the app and for the processes that run them. */
internal object InstalledGames {
  /** Folder for games copied by hand over USB (Android/data/<package>/files/games). */
  fun byHand(context: Context): File =
    File(context.getExternalFilesDir(null) ?: context.filesDir, "games").apply { mkdirs() }

  /**
   * Folder for games imported by the app. Internal storage: always owned by the
   * app (folders created from a PC inside Android/data can be unreadable).
   */
  fun imported(context: Context): File = File(context.filesDir, "games").apply { mkdirs() }

  fun isHandheld(dir: File): Boolean = dir.isDirectory && Handheld.isRomSystem(
    try {
      JSONObject(File(dir, "retrodex.json").readText()).optString("system", null)
    } catch (e: Exception) {
      null
    }
  )

  /** Folder that contains Game.ini: [dir] itself or a subfolder (max 3 levels). */
  fun find(dir: File, depth: Int = 0): File? {
    if (File(dir, "Game.ini").isFile || GameNames.adopt(dir)) return dir
    if (depth >= 3) return null
    return dir.listFiles()?.filter { it.isDirectory }?.sortedBy { it.name }
      ?.firstNotNullOfOrNull { find(it, depth + 1) }
  }

  /** The folder of every game: with Game.ini, or with retrodex.json for a ROM. */
  fun all(context: Context): List<File> =
    listOf(imported(context), byHand(context))
      .flatMap { it.listFiles()?.toList() ?: emptyList() }
      .filter { it.isDirectory }
      .sortedBy { it.name.lowercase() }
      .mapNotNull { if (isHandheld(it)) it else find(it) }

  @JvmStatic
  fun saveFolders(context: Context): SaveFolders =
    SaveFolders(context.filesDir, listOf(imported(context), byHand(context))) { all(context) }
}
