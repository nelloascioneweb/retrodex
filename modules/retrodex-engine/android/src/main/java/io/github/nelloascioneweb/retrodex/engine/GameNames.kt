package io.github.nelloascioneweb.retrodex.engine

import java.io.File
import java.io.IOException

/**
 * RPG Maker lets a game rename its program: with Uranium.exe the engine reads
 * Uranium.ini and Uranium.rgssad instead of Game.ini and Game.rgssad. Here
 * these games get the usual names, so the engine, the saves and the online
 * service find them like any other. X.ini stays too: the preload reads the
 * game's own name from it. Same rules in RetrodexImport.swift and in
 * desktop/src/archives.ts.
 */
internal object GameNames {
  private val archives = listOf("rgssad", "rgss2a", "rgss3a")
  private val scripts = listOf("data/scripts.rxdata", "data/scripts.rvdata", "data/scripts.rvdata2")

  /**
   * Folder ("" or "a/b/") and name ("uranium") of a game with other names in
   * this list of files, the closest to the top: X.ini next to X.rgssad, or to
   * X.exe and Data/Scripts. Null when there is none.
   */
  fun find(names: List<String>): Pair<String, String>? {
    val all = names.map { it.lowercase() }.toHashSet()
    return all.asSequence()
      .filter { it.endsWith(".ini") }
      .map { it.substringBeforeLast('/', "").let { d -> if (d.isEmpty()) "" else "$d/" } to it.substringAfterLast('/').removeSuffix(".ini") }
      .filter { (dir, name) ->
        name != "game" && (archives.any { "$dir$name.$it" in all } ||
          ("$dir$name.exe" in all && scripts.any { "$dir$it" in all }))
      }
      .minWithOrNull(compareBy({ it.first.length }, { it.first }, { it.second }))
  }

  /** Files of [dir] and of its Data folder, as [find] wants them. */
  private fun namesIn(dir: File): List<String> {
    val top = dir.list() ?: return emptyList()
    val data = top.firstOrNull { it.equals("Data", ignoreCase = true) }
    return top.toList() + (data?.let { File(dir, it).list() } ?: emptyArray()).map { "data/$it" }
  }

  /**
   * Gives the usual names to a game that has others. Also after a patch or a
   * new copy, which bring the game's own names again. True if [dir] has a
   * Game.ini in the end.
   */
  fun adopt(dir: File): Boolean {
    val ini = File(dir, "Game.ini")
    val top = dir.list() ?: return false
    // With a Game.exe the other program is not the game.
    if (ini.isFile && top.any { it.equals("Game.exe", ignoreCase = true) }) return true
    val name = find(namesIn(dir))?.takeIf { it.first.isEmpty() }?.second ?: return ini.isFile
    val own = top.first { it.equals("$name.ini", ignoreCase = true) }
    if (!Regex("(?im)^\\s*Scripts\\s*=").containsMatchIn(File(dir, own).readText(Charsets.ISO_8859_1))) return ini.isFile
    for (ext in archives) {
      val archive = top.firstOrNull { it.equals("$name.$ext", ignoreCase = true) } ?: continue
      top.filter { it.equals("Game.$ext", ignoreCase = true) }.forEach { File(dir, it).delete() }
      if (!File(dir, archive).renameTo(File(dir, "Game.$ext"))) throw IOException("Cannot rename $archive")
    }
    // mkxp.json can hold the program's name for the engine.
    top.firstOrNull { it.equals("mkxp.json", ignoreCase = true) }?.let { File(dir, it) }?.let { json ->
      val text = json.readText(Charsets.ISO_8859_1)
      val fixed = text.replace(Regex("(\"execName\"\\s*:\\s*\")" + Regex.escape(name) + "\"", RegexOption.IGNORE_CASE), "$1Game\"")
      if (fixed != text) json.writeText(fixed, Charsets.ISO_8859_1)
    }
    // Last: a folder with Game.ini is a finished game.
    File(dir, own).copyTo(ini, overwrite = true)
    return true
  }
}
