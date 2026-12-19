package io.github.nelloascioneweb.retrodex.engine

import android.app.Activity
import android.app.AlertDialog
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.RectF
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.SurfaceView
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.Toast
import android.window.OnBackInvokedCallback
import android.window.OnBackInvokedDispatcher
import com.mkxpz.MainActivity
import com.mkxpz.R
import com.mkxpz.gamepad.GamepadButton
import com.mkxpz.gamepad.GamepadDPad
import com.swordfish.libretrodroid.ShaderConfig
import com.swordfish.libretrodroid.Variable
import com.swordfish.libretrodroid.ViewportAlignment
import com.swordfish.libretrodroid.session.LibretroDroidSession
import com.swordfish.libretrodroid.session.SessionConfig
import com.swordfish.libretrodroid.session.SessionState
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import java.io.File
import java.text.DateFormat
import java.util.Date

/**
 * Plays GBA / GB / DS games with the libretro cores (mGBA, melonDS DS)
 * through LibretroDroid, in its own process (":emu"): the session is a
 * process-wide singleton, so the process ends with the game.
 *
 * On-screen buttons follow the console: GBA in landscape with the buttons in
 * the side bands; DS in portrait (two screens stacked, buttons below) or in
 * landscape (one big screen, the other small, swappable). Touches on the DS
 * touch screen go to the game.
 *
 * Saves: the cartridge save (SRAM) is kept in files/saves/<game>/game.sav,
 * the raw format PC emulators use, written when the game is paused or closed
 * and every minute while playing. Three save state slots per game.
 */
class HandheldActivity : Activity() {
  private enum class Mode { GBA, DS_PORTRAIT, DS_LANDSCAPE }

  private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
  private val handler = Handler(Looper.getMainLooper())
  private lateinit var root: FrameLayout
  private lateinit var surface: SurfaceView
  private lateinit var overlay: FrameLayout
  private lateinit var system: String
  private lateinit var saveDir: File
  private var mode = Mode.GBA
  private var swapped = false
  private var started = false
  private var menuOpen = false
  private var backCallback: Any? = null

  private val sramFile get() = File(saveDir, SRAM_FILE)
  /** Save state slots 1..STATE_SLOTS; slot 1 keeps the name of the old single quick save. */
  private fun stateFile(slot: Int) = File(saveDir, if (slot == 1) "quick.state" else "quick$slot.state")

  private val autosave = object : Runnable {
    override fun run() {
      saveSram()
      handler.postDelayed(this, AUTOSAVE_MS)
    }
  }

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    val gamePath = intent.getStringExtra(EXTRA_GAME_PATH)
    val rom = intent.getStringExtra(EXTRA_ROM)
    system = intent.getStringExtra(EXTRA_SYSTEM) ?: "gba"
    if (gamePath == null || rom == null || !File(rom).isFile) {
      Log.e(TAG, "Missing game: $gamePath / $rom")
      finish()
      return
    }
    saveDir = MainActivity.saveDirFor(this, gamePath).apply { mkdirs() }

    requestedOrientation = if (system == "nds") {
      ActivityInfo.SCREEN_ORIENTATION_FULL_USER
    } else {
      ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
    }
    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
      window.attributes.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
    }

    root = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
    surface = SurfaceView(this)
    overlay = FrameLayout(this)
    root.addView(surface, FrameLayout.LayoutParams(-1, -1))
    root.addView(overlay, FrameLayout.LayoutParams(-1, -1))
    setContentView(root)
    hideSystemBars()

    surface.setOnTouchListener { v, e -> onScreenTouch(v, e) }
    root.addOnLayoutChangeListener { _, l, t, r, b, ol, ot, or_, ob ->
      if (r - l != or_ - ol || b - t != ob - ot) handler.post { relayout() }
    }

    val core = if (system == "nds") "libmelondsds_libretro.so" else "libmgba_libretro.so"
    val config = SessionConfig(
      coreFilePath = File(applicationInfo.nativeLibraryDir, core).absolutePath,
      game = SessionConfig.GameSource.Path(rom),
      systemDirectory = File(filesDir, "emu/system").apply { mkdirs() }.absolutePath,
      savesDirectory = saveDir.absolutePath,
      variables = coreVariables(),
      shader = ShaderConfig.Default,
      viewportAlignment = if (system == "nds") ViewportAlignment.TOP else ViewportAlignment.CENTER,
      rumbleEventsEnabled = false,
      preferLowLatencyAudio = true,
      glesVersion = SessionConfig.GlesVersion.GLES_3,
      refreshRate = refreshRate(),
    )
    val sram = sramFile.takeIf { it.isFile && it.length() > 0 }?.readBytes()
    try {
      LibretroDroidSession.create(config, sram, null)
      LibretroDroidSession.attach(surface)
    } catch (e: Throwable) {
      Log.e(TAG, "Cannot start the emulator", e)
      Toast.makeText(this, getString(R.string.emu_error_start), Toast.LENGTH_LONG).show()
      finish()
      return
    }
    started = true
    scope.launch {
      LibretroDroidSession.state.collect { state ->
        if (state is SessionState.Ready && system == "nds") {
          // The layout given at start is for the orientation at start: if the
          // phone was turned while the game loaded (relayout could not reach
          // the core yet), send the layout for the orientation now.
          relayout()
        }
        if (state is SessionState.Failed) {
          Log.e(TAG, "Emulator failed", state.error)
          Toast.makeText(this@HandheldActivity, getString(R.string.emu_error_start), Toast.LENGTH_LONG).show()
          finish()
        }
      }
    }
    registerBack()
  }

  private fun refreshRate(): Float = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
    display?.refreshRate ?: 60f
  } else {
    @Suppress("DEPRECATION")
    windowManager.defaultDisplay.refreshRate
  }

  private fun setVariable(key: String, value: String) {
    scope.launch {
      try {
        LibretroDroidSession.updateVariables(Variable(key, value))
      } catch (e: Throwable) {
        Log.e(TAG, "Core option $key", e)
      }
    }
  }

  /** Core options: what a phone player expects, without menus to set. */
  private fun coreVariables(): Array<Variable> = if (system == "nds") {
    arrayOf(
      Variable("melonds_touch_mode", "touch"),
      Variable("melonds_show_cursor", "disabled"),
      Variable("melonds_number_of_screen_layouts", "1"),
      Variable("melonds_screen_layout1", dsLayout()),
      Variable("melonds_hybrid_ratio", "3"),
      Variable("melonds_hybrid_small_screen", "one"),
      Variable("melonds_screen_gap", "0"),
      Variable("melonds_show_current_layout", "disabled"),
      Variable("melonds_show_bios_warnings", "disabled"),
      Variable("melonds_show_unsupported_features", "disabled"),
      // SD card images for homebrew and DSi software: retail games never use
      // them, and creating them wrote ~570 MB and took over a minute at first start.
      Variable("melonds_homebrew_sdcard", "disabled"),
      Variable("melonds_dsi_sdcard", "disabled"),
    )
  } else {
    arrayOf(
      // Pressing left and right together breaks some games.
      Variable("mgba_allow_opposing_directions", "no"),
    )
  }

  private fun currentMode(): Mode {
    if (system != "nds") return Mode.GBA
    // The real size of the game view decides, once it is laid out: during a
    // rotation the configuration and the view size can briefly disagree.
    val w = if (::root.isInitialized) root.width else 0
    val h = if (::root.isInitialized) root.height else 0
    val portrait = if (w > 0 && h > 0) h >= w else
      resources.configuration.orientation == Configuration.ORIENTATION_PORTRAIT
    return if (portrait) Mode.DS_PORTRAIT else Mode.DS_LANDSCAPE
  }

  private fun dsLayout(): String = when (currentMode()) {
    // "Large screen": the small screen sits halfway down on the left, so the
    // buttons can go at the bottom, under the thumbs, without covering it.
    Mode.DS_LANDSCAPE -> if (swapped) "flipped-largescreen-bottom" else "flipped-largescreen-top"
    else -> "top-bottom"
  }

  override fun onConfigurationChanged(newConfig: Configuration) {
    super.onConfigurationChanged(newConfig)
    handler.post { relayout() }
  }

  /** Screen position and on-screen buttons for the current size and orientation. */
  private fun relayout() {
    val w = root.width.toFloat()
    val h = root.height.toFloat()
    if (w <= 0 || h <= 0) return
    mode = currentMode()
    // Before the core is ready this is skipped; the Ready state calls relayout again.
    if (system == "nds" && LibretroDroidSession.state.value is SessionState.Ready) {
      setVariable("melonds_screen_layout1", dsLayout())
    }
    val s = h / 380f
    LibretroDroidSession.viewport = when (mode) {
      // Big screen + small one halfway down at its left (16:9), against the
      // top left corner: the buttons go under the small screen and in the
      // band on the right. That band must hold the X/Y/A/B diamond, and the
      // small screen must end above the D-pad: the game gets a little smaller
      // rather than going under the buttons.
      Mode.DS_LANDSCAPE -> {
        val frame = minOf(h * 16f / 9f * DS_MAX_FRAME / 380f, w - DS_RIGHT_BAND * s, w)
        RectF(0f, 0f, frame / w, frame / (h * 16f / 9f))
      }
      // GBA (3:2) centred, keeping room on both sides for the buttons.
      Mode.GBA -> {
        val frame = minOf(h * 3f / 2f, w - 2 * GBA_SIDE_BAND * s, w)
        val fh = frame / (h * 3f / 2f)
        RectF((1f - frame / w) / 2f, (1f - fh) / 2f, (1f + frame / w) / 2f, (1f + fh) / 2f)
      }
      else -> RectF(0f, 0f, 1f, 1f)
    }
    buildControls(w, h)
  }

  private fun buildControls(w: Float, h: Float) {
    overlay.removeAllViews()
    // Sizes from the approved layout, drawn for a 380 px tall landscape
    // screen (or 380 px wide portrait one), scaled to this phone.
    when (mode) {
      Mode.GBA -> {
        val s = h / 380f
        val left = { x: Float -> x * s }
        val right = { x: Float, size: Float -> w - (x + size) * s }
        button("L", KeyEvent.KEYCODE_BUTTON_L1, left(14f), 14 * s, 96 * s, 32 * s, square = true)
        button("R", KeyEvent.KEYCODE_BUTTON_R1, right(14f, 96f), 14 * s, 96 * s, 32 * s, square = true)
        dpad(left(14f), 154 * s, 102 * s)
        button("A", KeyEvent.KEYCODE_BUTTON_A, right(12f, 54f), 150 * s, 54 * s, 54 * s)
        button("B", KeyEvent.KEYCODE_BUTTON_B, right(64f, 54f), 206 * s, 54 * s, 54 * s)
        button("SELECT", KeyEvent.KEYCODE_BUTTON_SELECT, left(18f), 320 * s, 90 * s, 28 * s, square = true)
        button("START", KeyEvent.KEYCODE_BUTTON_START, right(18f, 90f), 320 * s, 90 * s, 28 * s, square = true)
      }
      Mode.DS_PORTRAIT -> {
        val s = w / 380f
        // y measured from the bottom of a 780 px tall screen.
        val y = { top: Float -> h - (780f - top) * s }
        val right = { x: Float, size: Float -> w - (x + size) * s }
        button("L", KeyEvent.KEYCODE_BUTTON_L1, 14 * s, y(584f), 84 * s, 30 * s, square = true)
        button("R", KeyEvent.KEYCODE_BUTTON_R1, right(14f, 84f), y(584f), 84 * s, 30 * s, square = true)
        dpad(24 * s, y(626f), 120 * s)
        button("X", KeyEvent.KEYCODE_BUTTON_X, right(62f, 44f), y(620f), 44 * s, 44 * s)
        button("Y", KeyEvent.KEYCODE_BUTTON_Y, right(110f, 44f), y(664f), 44 * s, 44 * s)
        button("A", KeyEvent.KEYCODE_BUTTON_A, right(14f, 44f), y(664f), 44 * s, 44 * s)
        button("B", KeyEvent.KEYCODE_BUTTON_B, right(62f, 44f), y(708f), 44 * s, 44 * s)
        button("SELECT", KeyEvent.KEYCODE_BUTTON_SELECT, 132 * s, y(722f), 54 * s, 24 * s, square = true)
        button("START", KeyEvent.KEYCODE_BUTTON_START, 194 * s, y(722f), 54 * s, 24 * s, square = true)
      }
      Mode.DS_LANDSCAPE -> {
        val s = h / 380f
        val right = { x: Float, size: Float -> w - (x + size) * s }
        // The core puts the small screen halfway down on the left (y 118-237
        // at most): L and the swap button go above it, the D-pad and SELECT
        // under it, at the bottom, and the diamond at the bottom right, so
        // both thumbs rest low as on a real handheld. Same places when the
        // screens are swapped, as the small screen does not move.
        button("L", KeyEvent.KEYCODE_BUTTON_L1, 14 * s, 14 * s, 96 * s, 30 * s, square = true)
        button("R", KeyEvent.KEYCODE_BUTTON_R1, right(14f, 96f), 14 * s, 96 * s, 30 * s, square = true)
        swapButton(5 * s, 68 * s, 147 * s, 30 * s)
        dpad(26 * s, 244 * s, 100 * s)
        // Compact diamond (40) so it fits in the band at the right of the game.
        button("X", KeyEvent.KEYCODE_BUTTON_X, right(52f, 40f), 222 * s, 40 * s, 40 * s)
        button("Y", KeyEvent.KEYCODE_BUTTON_Y, right(96f, 40f), 264 * s, 40 * s, 40 * s)
        button("A", KeyEvent.KEYCODE_BUTTON_A, right(8f, 40f), 264 * s, 40 * s, 40 * s)
        button("B", KeyEvent.KEYCODE_BUTTON_B, right(52f, 40f), 306 * s, 40 * s, 40 * s)
        button("SELECT", KeyEvent.KEYCODE_BUTTON_SELECT, 31 * s, 350 * s, 90 * s, 24 * s, square = true)
        button("START", KeyEvent.KEYCODE_BUTTON_START, right(31f, 90f), 350 * s, 90 * s, 24 * s, square = true)
      }
    }
  }

  private fun place(v: View, x: Float, y: Float, width: Float, height: Float) {
    // The see-through look goes on a holder: the buttons set their own alpha
    // when pressed and back to 1 when released, which would leave them lit.
    val holder = FrameLayout(this)
    holder.alpha = BUTTON_ALPHA
    holder.addView(v, FrameLayout.LayoutParams(width.toInt(), height.toInt()))
    val lp = FrameLayout.LayoutParams(width.toInt(), height.toInt())
    lp.leftMargin = x.toInt()
    lp.topMargin = y.toInt()
    overlay.addView(holder, lp)
  }

  private fun button(label: String, key: Int, x: Float, y: Float, width: Float, height: Float, square: Boolean = false) {
    val b = GamepadButton(this)
    b.setBackgroundResource(if (square) R.drawable.gamepad_button_square else R.drawable.gamepad_button_circle)
    b.setForegroundText(label)
    b.setKey(key)
    b.setOnKeyDownListener { k -> LibretroDroidSession.sendKeyEvent(KeyEvent.ACTION_DOWN, k) }
    b.setOnKeyUpListener { k -> LibretroDroidSession.sendKeyEvent(KeyEvent.ACTION_UP, k) }
    place(b, x, y, width, height)
  }

  private fun dpad(x: Float, y: Float, size: Float) {
    val d = GamepadDPad(this)
    d.setBackgroundResource(R.drawable.gamepad_dpad_back)
    d.setForegroundResource(R.drawable.gamepad_dpad_front)
    d.setOnKeyDownListener { k -> LibretroDroidSession.sendKeyEvent(KeyEvent.ACTION_DOWN, k) }
    d.setOnKeyUpListener { k -> LibretroDroidSession.sendKeyEvent(KeyEvent.ACTION_UP, k) }
    place(d, x, y, size, size)
  }

  private fun swapButton(x: Float, y: Float, width: Float, height: Float) {
    val b = GamepadButton(this)
    b.setBackgroundResource(R.drawable.gamepad_button_square)
    b.setForegroundText("⇄")
    b.setOnKeyUpListener { swapScreens() }
    place(b, x, y, width, height)
  }

  private fun swapScreens() {
    swapped = !swapped
    // relayout sends the new layout to the core and moves the buttons, as the
    // small screen changes side (posted: this runs inside the swap button's
    // own touch handling, and relayout replaces that button).
    handler.post { relayout() }
  }

  /** DS touch screen: the core finds where the touch screen is in its layout. */
  private fun onScreenTouch(v: View, e: MotionEvent): Boolean {
    if (system != "nds" || v.width == 0 || v.height == 0) return false
    when (e.actionMasked) {
      MotionEvent.ACTION_DOWN, MotionEvent.ACTION_MOVE -> {
        // Normalized device coordinates, as LibretroDroid's layout expects.
        val x = e.x / v.width * 2f - 1f
        val y = e.y / v.height * 2f - 1f
        LibretroDroidSession.sendTouchEvent(x, y)
      }
      MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> LibretroDroidSession.sendTouchEvent(-10f, -10f)
    }
    return true
  }

  // ---------------------------------------------------------------- menu

  private fun registerBack() {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
      val cb = OnBackInvokedCallback { openMenu() }
      onBackInvokedDispatcher.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT, cb)
      backCallback = cb
    }
  }

  @Deprecated("Back on Android 12 and older")
  override fun onBackPressed() {
    openMenu()
  }

  override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
    // A physical gamepad: its buttons go to the game.
    if (keyCode != KeyEvent.KEYCODE_BACK && (KeyEvent.isGamepadButton(keyCode) || isDpad(keyCode))) {
      LibretroDroidSession.sendKeyEvent(KeyEvent.ACTION_DOWN, keyCode)
      return true
    }
    return super.onKeyDown(keyCode, event)
  }

  override fun onKeyUp(keyCode: Int, event: KeyEvent): Boolean {
    if (keyCode != KeyEvent.KEYCODE_BACK && (KeyEvent.isGamepadButton(keyCode) || isDpad(keyCode))) {
      LibretroDroidSession.sendKeyEvent(KeyEvent.ACTION_UP, keyCode)
      return true
    }
    return super.onKeyUp(keyCode, event)
  }

  private fun isDpad(k: Int) = k == KeyEvent.KEYCODE_DPAD_UP || k == KeyEvent.KEYCODE_DPAD_DOWN ||
    k == KeyEvent.KEYCODE_DPAD_LEFT || k == KeyEvent.KEYCODE_DPAD_RIGHT

  private fun openMenu() {
    if (menuOpen || !started) return
    menuOpen = true
    LibretroDroidSession.stop()
    // A slot list opened from this menu keeps the game paused until it closes.
    var slotsOpen = false
    val items = mutableListOf(
      getString(R.string.emu_continue) to { },
      getString(R.string.emu_save_state) to { slotsOpen = true; openSlots(save = true) },
      getString(R.string.emu_load_state) to { slotsOpen = true; openSlots(save = false) },
    )
    if (mode == Mode.DS_LANDSCAPE) items.add(getString(R.string.emu_swap_screens) to { swapScreens() })
    items.add(getString(R.string.back_to_library) to { exitGame() })
    AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert)
      .setTitle(intent.getStringExtra(EXTRA_TITLE) ?: "")
      .setItems(items.map { it.first }.toTypedArray()) { _, which -> items[which].second() }
      .setOnDismissListener { if (!slotsOpen) closeMenu() }
      .show()
  }

  private fun closeMenu() {
    menuOpen = false
    if (!isFinishing) {
      LibretroDroidSession.start()
      hideSystemBars()
    }
  }

  /** The three slots, each with the date and time it was saved, or "empty". */
  private fun openSlots(save: Boolean) {
    val format = DateFormat.getDateTimeInstance(DateFormat.SHORT, DateFormat.SHORT)
    val labels = (1..STATE_SLOTS).map { slot ->
      val file = stateFile(slot)
      val info = if (file.isFile) format.format(Date(file.lastModified())) else getString(R.string.emu_slot_empty)
      getString(R.string.emu_slot, slot, info)
    }
    AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert)
      .setTitle(getString(if (save) R.string.emu_save_state else R.string.emu_load_state))
      .setItems(labels.toTypedArray()) { _, which -> if (save) saveState(which + 1) else loadState(which + 1) }
      .setOnDismissListener { closeMenu() }
      .show()
  }

  private fun saveState(slot: Int) {
    scope.launch {
      val ok = try {
        val data = LibretroDroidSession.serializeState()
        withContext(Dispatchers.IO) { writeAtomically(stateFile(slot), data) }
        true
      } catch (e: Throwable) {
        Log.e(TAG, "Save state failed", e)
        false
      }
      toast(if (ok) R.string.emu_state_saved else R.string.emu_state_error)
    }
  }

  private fun loadState(slot: Int) {
    val file = stateFile(slot)
    if (!file.isFile) {
      toast(R.string.emu_no_state)
      return
    }
    scope.launch {
      val ok = try {
        val data = withContext(Dispatchers.IO) { file.readBytes() }
        LibretroDroidSession.unserializeState(data)
      } catch (e: Throwable) {
        Log.e(TAG, "Load state failed", e)
        false
      }
      toast(if (ok) R.string.emu_state_loaded else R.string.emu_state_error)
    }
  }

  private fun toast(res: Int) = Toast.makeText(this, getString(res), Toast.LENGTH_SHORT).show()

  // ---------------------------------------------------------------- saves

  /** Writes the cartridge save if the core has one (melonDS DS keeps its own). */
  private fun saveSram() {
    if (!started) return
    scope.launch {
      try {
        val data = LibretroDroidSession.serializeSRAM()
        if (data.isNotEmpty()) withContext(Dispatchers.IO) { writeAtomically(sramFile, data) }
      } catch (e: Throwable) {
        Log.e(TAG, "SRAM save failed", e)
      }
    }
  }

  private fun saveSramNow() {
    if (!started) return
    try {
      runBlocking {
        val data = withTimeout(3000) { LibretroDroidSession.serializeSRAM() }
        if (data.isNotEmpty()) writeAtomically(sramFile, data)
      }
    } catch (e: Throwable) {
      Log.e(TAG, "SRAM save failed", e)
    }
  }

  private fun writeAtomically(file: File, data: ByteArray) {
    val tmp = File(file.path + ".part")
    tmp.writeBytes(data)
    if (!tmp.renameTo(file)) {
      file.delete()
      tmp.renameTo(file)
    }
  }

  private fun exitGame() {
    saveSramNow()
    finish()
  }

  // ---------------------------------------------------------------- lifecycle

  override fun onResume() {
    super.onResume()
    hideSystemBars()
    if (started && !menuOpen) LibretroDroidSession.start()
    handler.postDelayed(autosave, AUTOSAVE_MS)
  }

  override fun onPause() {
    handler.removeCallbacks(autosave)
    if (started) {
      LibretroDroidSession.stop()
      saveSram()
    }
    super.onPause()
  }

  override fun onDestroy() {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
      (backCallback as? OnBackInvokedCallback)?.let { onBackInvokedDispatcher.unregisterOnBackInvokedCallback(it) }
    }
    if (started) {
      saveSramNow()
      try {
        LibretroDroidSession.detach()
        LibretroDroidSession.destroy()
      } catch (e: Throwable) {
        Log.e(TAG, "Emulator shutdown", e)
      }
    }
    scope.cancel()
    super.onDestroy()
    // The emulator process only ever runs one game.
    if (isFinishing) android.os.Process.killProcess(android.os.Process.myPid())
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

  companion object {
    private const val TAG = "Retrodex[Handheld]"
    const val EXTRA_GAME_PATH = "gamePath"
    const val EXTRA_SYSTEM = "system"
    const val EXTRA_ROM = "rom"
    const val EXTRA_TITLE = "title"
    /** Cartridge save in files/saves/<game>/ (raw SRAM, the same as a .sav on PC). */
    const val SRAM_FILE = "game.sav"
    private const val AUTOSAVE_MS = 60_000L
    private const val STATE_SLOTS = 3
    private const val BUTTON_ALPHA = 0.55f
    /** Width kept free at the right of the DS landscape picture (layout units of 380 = height). */
    private const val DS_RIGHT_BAND = 150f
    /** Tallest DS landscape game (of 380): its small screen then ends at 238, above the D-pad. */
    private const val DS_MAX_FRAME = 357f
    /** Width kept free on each side of the GBA picture. */
    private const val GBA_SIDE_BAND = 124f
  }
}
