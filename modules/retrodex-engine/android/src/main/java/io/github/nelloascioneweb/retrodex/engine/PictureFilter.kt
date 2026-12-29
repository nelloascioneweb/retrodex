package io.github.nelloascioneweb.retrodex.engine

import android.app.Activity
import android.app.AlertDialog
import android.content.Context
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.RelativeSizeSpan
import android.util.Log
import android.view.Gravity
import com.mkxpz.R
import com.swordfish.libretrodroid.ShaderConfig
import java.io.File
import java.io.IOException

/**
 * The picture filter of the games, chosen in the Settings or in a game's menu:
 * one for all of them, none until the player picks one. The names are the same
 * on every device (RetrodexFilter.h on iPhone and computers) and in the engine
 * of the RPG Maker games, with the same numbers (engine/patches/0017); "sharp"
 * is only here, because the others are sharp already.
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

    fun interface OnPick {
      fun picked(filter: PictureFilter)
    }

    /** The filters, each with a few words on what it does. Once shown, give it to [aside]. */
    fun dialog(activity: Activity, now: PictureFilter, pick: OnPick): AlertDialog {
      val names = entries.map { f ->
        SpannableStringBuilder(activity.getString(f.title)).append("\n").append(
          activity.getString(f.note), RelativeSizeSpan(0.8f), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
        )
      }
      return AlertDialog.Builder(activity, android.R.style.Theme_Material_Dialog_Alert)
        .setTitle(R.string.emu_filter)
        .setSingleChoiceItems(names.toTypedArray<CharSequence>(), entries.indexOf(now)) { _, which -> pick.picked(entries[which]) }
        .setPositiveButton(R.string.emu_cheats_back, null)
        .create()
    }

    /** At the side, or at the bottom upright, with nothing dark over the game: its picture is what one looks at. */
    fun aside(dialog: AlertDialog, width: Int, height: Int) {
      dialog.window?.apply {
        setDimAmount(0f)
        if (width > height) {
          setGravity(Gravity.END or Gravity.CENTER_VERTICAL)
          setLayout(minOf(width / 2, (340 * context.resources.displayMetrics.density).toInt()), -2)
        } else {
          setGravity(Gravity.BOTTOM)
        }
      }
    }
  }
}
