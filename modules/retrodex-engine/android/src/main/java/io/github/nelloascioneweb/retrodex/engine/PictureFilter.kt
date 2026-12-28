package io.github.nelloascioneweb.retrodex.engine

import android.content.Context
import android.util.Log
import com.swordfish.libretrodroid.ShaderConfig
import java.io.File
import java.io.IOException

/**
 * The picture filter of GBA and DS games, chosen in the Settings or in a
 * game's menu: one for all of them, none until the player picks one. The
 * names are the same on every device (RetrodexFilter.h on iPhone and
 * computers); "sharp" is only here, because the others are sharp already.
 */
enum class PictureFilter(val id: String, val title: Int, val note: Int) {
  NONE("none", R.string.emu_filter_none, R.string.emu_filter_none_note),
  SHARP("sharp", R.string.emu_filter_sharp, R.string.emu_filter_sharp_note),
  SMOOTH("smooth", R.string.emu_filter_smooth, R.string.emu_filter_smooth_note),
  LCD("lcd", R.string.emu_filter_lcd, R.string.emu_filter_lcd_note),
  CRT("crt", R.string.emu_filter_crt, R.string.emu_filter_crt_note);

  fun shader(system: String): ShaderConfig = when (this) {
    NONE -> ShaderConfig.Default
    SHARP -> ShaderConfig.Sharp
    // A DS has twice the pixels of a GBA, on smaller screens.
    SMOOTH -> ShaderConfig.XBRZ(if (system == "nds") 3 else 4)
    LCD -> ShaderConfig.LCD
    CRT -> ShaderConfig.CRT
  }

  companion object {
    /** A file, not SharedPreferences: games run in a process of their own, and the two would not see each other's changes. */
    private fun file(context: Context) = File(context.filesDir, "picture-filter")

    fun named(id: String) = entries.find { it.id == id } ?: NONE

    fun chosen(context: Context): PictureFilter = try {
      named(file(context).readText().trim())
    } catch (_: IOException) {
      NONE
    }

    fun choose(context: Context, filter: PictureFilter) {
      try {
        file(context).writeText(filter.id)
      } catch (e: IOException) {
        Log.w("Retrodex", "Filter not kept", e)
      }
    }
  }
}
