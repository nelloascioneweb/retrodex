package io.github.nelloascioneweb.retrodex.engine

import android.app.Activity
import android.content.pm.ActivityInfo
import android.graphics.Color
import android.graphics.RectF
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.RelativeLayout
import android.window.OnBackInvokedCallback
import android.window.OnBackInvokedDispatcher
import com.mkxpz.gamepad.DsScreens
import com.mkxpz.gamepad.Gamepad
import com.mkxpz.gamepad.GamepadConfig
import com.mkxpz.gamepad.PadEditor
import com.mkxpz.gamepad.PadStore
import com.mkxpz.gamepad.SampleGame

/**
 * "Button and screen layout" for RPG Maker games, opened from the Settings:
 * the buttons of a game (the same [Gamepad] as com.mkxpz.MainActivity) and
 * the page that moves them ([PadEditor]), around a picture in place of the
 * game. Sideways or upright as the Settings say. GBA and DS games have theirs
 * in [HandheldActivity], which draws their buttons.
 */
class PadSetupActivity : Activity() {
  private lateinit var root: FrameLayout
  private lateinit var sample: SampleGame
  private val gamepad = Gamepad()
  private var upright = false
  private var editor: PadEditor? = null
  private var waited = false // the turn did not come: see show
  private var backCallback: Any? = null

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    upright = intent.getBooleanExtra(HandheldActivity.EXTRA_UPRIGHT, false)
    requestedOrientation =
      if (upright) ActivityInfo.SCREEN_ORIENTATION_PORTRAIT else ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
      window.attributes.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
    }
    root = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
    sample = SampleGame(this, 640, 480, 1)
    val buttons = RelativeLayout(this)
    root.addView(sample, FrameLayout.LayoutParams(-1, -1))
    root.addView(buttons, FrameLayout.LayoutParams(-1, -1))
    setContentView(root)
    hideSystemBars()

    gamepad.init(GamepadConfig(), false, upright)
    gamepad.setOnKeyDownListener { }
    gamepad.setOnKeyUpListener { }
    gamepad.attachTo(this, buttons)
    // Most games have the speed button: it is placed with the others.
    gamepad.setSpeed("1x")
    gamepad.setEditing(true)
    // At the first layout, and again on another screen size (a foldable phone).
    gamepad.setOnHomeChanged { show() }

    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
      val cb = OnBackInvokedCallback { editor?.back() }
      onBackInvokedDispatcher.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT, cb)
      backCallback = cb
    }
  }

  /** The picture where a game has it on this screen: all the height sideways, under the camera upright. */
  private fun pictureHome(): DsScreens? {
    if (!upright) return null
    val cutout = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) root.rootWindowInsets?.displayCutout?.safeInsetTop ?: 0 else 0
    return DsScreens.upright(root.width.toDouble(), root.height.toDouble(), cutout.toDouble(), 0.75)
  }

  private fun show() {
    val home = gamepad.homeLayout() ?: return
    val w = root.width.toFloat()
    val h = root.height.toFloat()
    if (w <= 0 || h <= 0 || isFinishing) return
    // Not on the screen as it was a moment before the turn (the Settings stand): places
    // read at that size would not be the saved ones, and the page would ask to save them.
    // A screen that does not turn (a big tablet may refuse) gets the page all the same.
    if (editor == null && (h > w) != upright && !waited) {
      root.postDelayed({ waited = true; show() }, 1500)
      return
    }
    val at = pictureHome()
    if (at == null) {
      val frame = minOf(w, h * 4f / 3f)
      sample.put(RectF((w - frame) / 2f, (h - frame * 0.75f) / 2f, (w + frame) / 2f, (h + frame * 0.75f) / 2f))
    } else {
      // The page draws the picture itself, where the player puts it.
      sample.put()
    }
    val page = editor ?: PadEditor(this) {
      editor = null
      finish()
    }.also {
      editor = it
      root.addView(it, FrameLayout.LayoutParams(-1, -1))
      it.setPicture(sample.picture())
    }
    page.show(gamepad.kind(), home, at)
  }

  @Deprecated("Back on Android 12 and older")
  override fun onBackPressed() {
    editor?.back() ?: finish()
  }

  override fun onDestroy() {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
      (backCallback as? OnBackInvokedCallback)?.let { onBackInvokedDispatcher.unregisterOnBackInvokedCallback(it) }
    }
    super.onDestroy()
  }

  override fun onWindowFocusChanged(hasFocus: Boolean) {
    super.onWindowFocusChanged(hasFocus)
    if (hasFocus) hideSystemBars()
  }

  private fun hideSystemBars() {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
      window.setDecorFitsSystemWindows(false)
      window.insetsController?.let {
        it.hide(WindowInsets.Type.systemBars())
        it.systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
      }
    } else {
      @Suppress("DEPRECATION")
      window.decorView.systemUiVisibility = (View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY or View.SYSTEM_UI_FLAG_FULLSCREEN or
        View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_LAYOUT_STABLE or
        View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN)
    }
  }
}
