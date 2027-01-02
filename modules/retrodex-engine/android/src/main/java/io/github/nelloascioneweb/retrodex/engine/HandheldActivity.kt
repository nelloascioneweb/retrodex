package io.github.nelloascioneweb.retrodex.engine

import android.app.Activity
import android.app.AlertDialog
import android.app.Dialog
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.graphics.RectF
import android.hardware.input.InputManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.text.format.DateUtils
import android.util.TypedValue
import android.view.Gravity
import android.util.Log
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.SurfaceView
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.Switch
import android.widget.TextView
import android.widget.Toast
import android.window.OnBackInvokedCallback
import android.window.OnBackInvokedDispatcher
import com.mkxpz.DsText
import com.mkxpz.DsWords
import com.mkxpz.ErrorReports
import com.mkxpz.GbaWords
import com.mkxpz.MainActivity
import com.mkxpz.R
import com.mkxpz.Subtitles
import com.mkxpz.gamepad.GamepadButton
import com.mkxpz.gamepad.GamepadDPad
import com.mkxpz.gamepad.PadEditor
import com.mkxpz.gamepad.SampleGame
import com.mkxpz.gamepad.DsScreens
import com.mkxpz.gamepad.PadLayout
import com.mkxpz.gamepad.PadStore
import com.swordfish.libretrodroid.Variable
import com.swordfish.libretrodroid.ViewportAlignment
import com.swordfish.libretrodroid.session.LibretroDroidSession
import com.swordfish.libretrodroid.session.SessionConfig
import com.swordfish.libretrodroid.session.SessionState
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import java.io.File
import java.io.IOException

/**
 * Plays GBA / GB / DS games with the libretro cores (mGBA, melonDS DS)
 * through LibretroDroid, in its own process (":emu"): the session is a
 * process-wide singleton, so the process ends with the game.
 *
 * On-screen buttons follow the console: GBA in landscape with the buttons in
 * the side bands, or upright when chosen in the Settings (the picture above,
 * the buttons below, and never turning with the phone); DS in portrait (two screens stacked, buttons below) or in
 * landscape (one big screen, the other small, swappable), or where the player
 * puts them ([DsScreens]). Touches on the DS touch screen go to the game.
 *
 * Saves: the cartridge save (SRAM) is kept in files/saves/<game>/game.sav,
 * the raw format PC emulators use, written when the game is paused or closed
 * and every minute while playing. Three save state slots per game,
 * each with a picture of the game and the time it was saved.
 *
 * Resume: leaving the game (Library, home, another app) keeps a resume
 * state, and the next start goes on from there, unless the cartridge save
 * is newer (the game was saved after it, e.g. the app was closed while the
 * resume could not be written). "Start over" in the menu restarts the game.
 */
class HandheldActivity : Activity() {
  private enum class Mode { GBA, GBA_PORTRAIT, DS_PORTRAIT, DS_LANDSCAPE }

  /** Italian subtitles over the dialogues of GBA and DS games. */
  private var words: Subtitles.Engine? = null
  private var subtitles: Subtitles? = null
  private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
  private val handler = Handler(Looper.getMainLooper())
  private lateinit var root: FrameLayout
  private lateinit var surface: SurfaceView
  private lateinit var overlay: FrameLayout
  private lateinit var system: String
  private lateinit var saveDir: File
  private var mode = Mode.GBA
  /** The player chose to hold the phone upright (Settings, "Games screen"); a DS game turns with the phone anyway. */
  private var upright = false
  private var setupWaited = false // the turn did not come: see relayout
  /** Where the two DS screens are, or the picture of an upright game, for the size and orientation of now. */
  private var screens: DsScreens? = null
  private var started = false
  /** "Button and screen layout" opened from the Settings: no game, a picture in its place, and only that page. */
  private var setup = false
  private var sample: SampleGame? = null
  private var menuOpen = false
  private val padStore by lazy { PadStore(this) }
  /** The buttons where the app puts them, for the size and orientation of now. */
  private var padHome: PadLayout? = null
  /** Open while the player moves the buttons; the game waits. */
  private var padEditor: PadEditor? = null
  /** The player is using a controller, or the buttons of a console like the Retroid: those on the screen are away. */
  private var padHidden = false
  private var dialog: Dialog? = null
  private var backCallback: Any? = null

  private val saveRoom get() = File(filesDir, "save-room")
  private val sramFile get() = File(saveDir, SRAM_FILE)
  /** Slot 1 keeps the name of the single quick save of 0.2.15, so it is not lost. */
  private fun stateFile(slot: Int) = File(saveDir, when (slot) {
    1 -> "quick.state"
    in QUICKS -> "rapid-${1 - slot}.state"
    else -> "state-$slot.state"
  })
  private fun thumbFile(slot: Int) = File(saveDir, if (slot in QUICKS) "rapid-${1 - slot}.png" else "state-$slot.png")
  private fun slotName(slot: Int) = when (slot) {
    QUICK -> getString(R.string.emu_slot_quick)
    in QUICKS -> getString(R.string.emu_slot_quick_before, -slot)
    else -> getString(R.string.emu_slot_name, slot)
  }
  /** The moment before the last state was loaded, to go back to after a wrong touch. Only of this run of the game. */
  private val beforeLoadFile get() = File(saveDir, "before-load.state")
  private var canUndoLoad = false
  /** A state is being written or read: a second touch of the quick buttons waits for the next one. */
  private var stateBusy = false
  private val quickKeys get() = getSharedPreferences("handheld", MODE_PRIVATE).getBoolean("quick-keys", true)
  private var filter = PictureFilter.NONE
  private val resumeFile get() = File(saveDir, RESUME_FILE)
  private var resumeChecked = false

  private val autosave = object : Runnable {
    override fun run() {
      watchSram()
      handler.postDelayed(this, AUTOSAVE_MS)
    }
  }
  // A game takes seconds to write its save: a file copied half way through is
  // a damaged save. It is whole once the memory has been still for [stillMs] of
  // the game (not of the clock: a paused game writes nothing, and a slow phone
  // stretches the pauses the game makes between one part and the next). Games that
  // never stop writing are not waited for longer than SAVING_MAX_MS.
  private var sramSeen: ByteArray? = null
  private var sramWriting = false
  /** The last save did not fit on the storage: it is tried again. */
  private var notSaved = false
  private var sramSince = 0L
  private var sramChanged = 0L
  private var leaving = false

  /** DS games stop for seconds between the parts of a save. */
  private val stillMs get() = if (system == "nds") 6_000L else 2_000L

  /** How long the game has run, in its own time: at most what the clock says, less when the phone is slow. */
  private var ranMs = 0L
  private var runningFrom: Long? = null
  private var stepsFrom = 0
  private fun ran(): Long {
    val from = runningFrom ?: return ranMs
    val now = SystemClock.elapsedRealtime()
    val steps = LibretroDroidSession.steps
    ranMs += minOf(now - from, (steps - stepsFrom) * 1000L / 60) * LibretroDroidSession.frameSpeed
    runningFrom = now
    stepsFrom = steps
    return ranMs
  }

  /** 1, 2 or 3 times the console's speed: the player's choice, 1 at every start. */
  private var speed = 1
  private var speedView: GamepadButton? = null

  private fun changeSpeed(to: Int) {
    if (leaving || to == speed) return
    // The time so far went by at the old speed.
    ran()
    logSpeed()
    speed = to
    LibretroDroidSession.frameSpeed = to
    showSpeed()
  }

  private fun showSpeed() {
    val b = speedView ?: return
    b.setBackgroundResource(if (speed > 1) R.drawable.gamepad_button_lit else R.drawable.gamepad_button_square)
    b.setForegroundText("${speed}x")
    (b.parent as? View)?.alpha = if (speed > 1) 0.9f else BUTTON_ALPHA
  }

  /** The speed really reached: a slow phone does not get to the one asked for. */
  private var speedFrom = 0L
  private var speedSteps = 0
  private var reached = 1.0
  private fun logSpeed() {
    val now = SystemClock.elapsedRealtime()
    val steps = LibretroDroidSession.steps
    if (speed > 1 && speedFrom > 0 && now - speedFrom > 1000) {
      reached = (steps - speedSteps) * speed * 1000.0 / 60 / (now - speedFrom)
      Log.i(TAG, "speed ${speed}x, reached %.2fx".format(java.util.Locale.ROOT, reached))
    }
    speedFrom = if (runningFrom != null) now else 0L
    speedSteps = steps
  }

  private fun setRunning(on: Boolean) {
    if (!on) {
      logSpeed()
      speedFrom = 0L
    }
    ran()
    stepsFrom = LibretroDroidSession.steps
    runningFrom = if (on) SystemClock.elapsedRealtime() else null
    if (on) logSpeed()
    if (on) LibretroDroidSession.start() else LibretroDroidSession.stop()
  }

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    val gamePath = intent.getStringExtra(EXTRA_GAME_PATH)
    val rom = intent.getStringExtra(EXTRA_ROM)
    system = intent.getStringExtra(EXTRA_SYSTEM) ?: "gba"
    setup = intent.getBooleanExtra(EXTRA_SETUP, false)
    if (!setup && (gamePath == null || rom == null || !File(rom).isFile)) {
      Log.e(TAG, "Missing game: $gamePath / $rom")
      finish()
      return
    }
    saveDir = if (setup) cacheDir else MainActivity.saveDirFor(this, gamePath).apply { mkdirs() }
    // Of the run before: its way back is not offered any more.
    if (!setup) beforeLoadFile.delete()

    upright = system != "nds" && intent.getBooleanExtra(EXTRA_UPRIGHT, false)
    requestedOrientation = when {
      system == "nds" -> ActivityInfo.SCREEN_ORIENTATION_FULL_USER
      upright -> ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
      else -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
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

    // The cutout can be known only after the first layout.
    var cutout = 0
    root.setOnApplyWindowInsetsListener { v, insets ->
      if (cutoutTop() != cutout) {
        cutout = cutoutTop()
        handler.post { relayout() }
      }
      v.onApplyWindowInsets(insets)
    }

    if (setup) {
      // Nothing to run: the page opens at the first layout (relayout) and closing it ends this.
      surface.visibility = View.GONE
      sample = (if (system == "nds") SampleGame(this, 256, 192, 2) else SampleGame(this, 240, 160, 1)).also {
        root.addView(it, 1, FrameLayout.LayoutParams(-1, -1))
      }
      registerBack()
      return
    }

    filter = PictureFilter.chosen(this)
    Log.i(TAG, "filter ${filter.id}")
    val core = if (system == "nds") "libmelondsds_libretro.so" else "libmgba_libretro.so"
    val config = SessionConfig(
      coreFilePath = File(applicationInfo.nativeLibraryDir, core).absolutePath,
      game = SessionConfig.GameSource.Path(checkNotNull(rom)), // checked above: only the Settings come without one
      systemDirectory = File(filesDir, "emu/system").apply { mkdirs() }.absolutePath,
      savesDirectory = saveDir.absolutePath,
      variables = coreVariables() + trialVariables(),
      shader = filter.shader(system),
      viewportAlignment = if (system == "nds") ViewportAlignment.TOP else ViewportAlignment.CENTER,
      rumbleEventsEnabled = false,
      preferLowLatencyAudio = true,
      glesVersion = SessionConfig.GlesVersion.GLES_3,
      refreshRate = refreshRate(),
    )
    scope.launch(Dispatchers.IO) { SaveRoom.keep(saveRoom) }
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
    startSubtitles(rom!!, File(applicationInfo.nativeLibraryDir, core).absolutePath)
    scope.launch {
      LibretroDroidSession.state.collect { state ->
        if (state is SessionState.Ready && !resumeChecked) {
          resumeChecked = true
          resume()
        }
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
    inputs.registerInputDeviceListener(controllers, handler)
  }

  private fun startSubtitles(rom: String, core: String) {
    if (system != "gba" && system != "nds") return
    scope.launch {
      val reader: Subtitles.Engine = withContext(Dispatchers.IO) {
        if (system == "gba") GbaWords(File(rom).readBytes())
        else DsWords.of(
          File(rom).inputStream().use { f -> ByteArray(16).also { f.read(it) } }.let { String(it, 12, 4, Charsets.ISO_8859_1) },
          core,
          assets.open("subs/species.txt").use { String(it.readBytes()) },
        )
      } ?: return@launch
      words = reader
      val strip = Subtitles(this@HandheldActivity, root, surface, reader, intent.getStringExtra(EXTRA_GAME_PATH))
      subtitles = strip
      relayout()
      while (true) {
        delay(SUBTITLES_MS)
        if (!strip.on() || runningFrom == null || leaving || stateBusy || !resumeChecked) continue
        try {
          if (reader is GbaWords) {
            val state = LibretroDroidSession.serializeState()
            withContext(Dispatchers.Default) { reader.look(state) }
          } else if (reader is DsWords && withContext(Dispatchers.Default) { reader.look() }) {
            // Is the window of the dialogue still there?
            val picture = LibretroDroidSession.takeScreenshot(DsText.WIDE, DsText.HIGH)
            val small = if (picture.width == DsText.WIDE && picture.height == DsText.HIGH) picture
              else Bitmap.createScaledBitmap(picture, DsText.WIDE, DsText.HIGH, true)
            val dots = IntArray(DsText.WIDE * DsText.HIGH)
            small.getPixels(dots, 0, DsText.WIDE, 0, 0, DsText.WIDE, DsText.HIGH)
            reader.seen(dots)
          }
        } catch (e: kotlinx.coroutines.CancellationException) {
          throw e
        } catch (e: Throwable) {
          Log.w(TAG, "No words", e)
        }
      }
    }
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
      // Always one above the other: the app itself puts each screen in its place.
      Variable("melonds_screen_layout1", "top-bottom"),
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
      // The console's clock is the phone's: going on from a saved point brought back the time of then.
      Variable("melonds_start_time_mode", "sync"),
    )
  } else {
    arrayOf(
      // Pressing left and right together breaks some games.
      Variable("mgba_allow_opposing_directions", "no"),
    )
  }

  /** Core options from cloud/phone-test only ("key=value;…"); no other app can start this screen. */
  private fun trialVariables(): Array<Variable> =
    intent.getStringExtra(EXTRA_VARIABLES).orEmpty().split(';').filter { '=' in it }
      .map { Variable(it.substringBefore('='), it.substringAfter('=')) }.toTypedArray()

  private fun currentMode(): Mode {
    if (system != "nds") return if (upright) Mode.GBA_PORTRAIT else Mode.GBA
    // The real size of the game view decides, once it is laid out: during a
    // rotation the configuration and the view size can briefly disagree.
    val w = if (::root.isInitialized) root.width else 0
    val h = if (::root.isInitialized) root.height else 0
    val portrait = if (w > 0 && h > 0) h >= w else
      resources.configuration.orientation == Configuration.ORIENTATION_PORTRAIT
    return if (portrait) Mode.DS_PORTRAIT else Mode.DS_LANDSCAPE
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
    screens = screensHome(w, h)?.apply { load(padStore.load(PadStore.screens(padKind()))) }
    if (system == "nds") {
      showScreens(w, h)
    } else {
      showPicture(w, h)
    }
    if (!leaving) buildControls(w, h)
    padEditor?.let { showIn(it, w, h) }
    // Not on the screen as it was a moment before the turn (the Settings stand): places
    // read at that size would not be the saved ones, and the page would ask to save them.
    // A screen that does not turn (a big tablet may refuse) gets the page all the same.
    if (setup && padEditor == null && !isFinishing) {
      if (system == "nds" || (h > w) == upright || setupWaited) openPadEditor()
      else handler.postDelayed({ setupWaited = true; relayout() }, 1500)
    }
  }

  /** The one picture of a GBA or Game Boy game. */
  private fun showPicture(w: Float, h: Float) {
    val at = if (mode == Mode.GBA_PORTRAIT) {
      val r = screens!!.get(DsScreens.UPPER)
      RectF(r.x.toFloat(), r.y.toFloat(), r.right().toFloat(), r.bottom().toFloat())
    } else {
      // GBA (3:2) centred, keeping room on both sides for the buttons when they are there.
      val band = if (padHidden) 0f else GBA_SIDE_BAND * h / 380f
      val frame = minOf(h * 3f / 2f, w - 2 * band)
      RectF((w - frame) / 2f, (h - frame * 2f / 3f) / 2f, (w + frame) / 2f, (h + frame * 2f / 3f) / 2f)
    }
    sample?.put(at)
    words?.place(at.left.toDouble(), at.top.toDouble(), at.width().toDouble(), at.height().toDouble())
    subtitles?.moved()
    if (started) LibretroDroidSession.viewport = RectF(at.left / w, at.top / h, at.right / w, at.bottom / h)
  }

  /** The editor gets screens of its own: what the player moves there is not saved yet. */
  private fun showIn(editor: PadEditor, w: Float, h: Float) =
    editor.show(padKind(), padHome, screensHome(w, h))

  /** What the player can place besides the buttons, where the app puts it: null sideways with one picture. */
  private fun screensHome(w: Float, h: Float): DsScreens? = when {
    system == "nds" -> dsScreens(w, h)
    mode == Mode.GBA_PORTRAIT -> DsScreens.upright(w.toDouble(), h.toDouble(), cutoutTop().toDouble(), pictureShape())
    else -> null
  }

  /** Height of the picture for one of width: a Game Boy is almost square. */
  private fun pictureShape() = if (system == "gba") 2.0 / 3 else 0.9

  /** The page of the buttons places screens too. */
  private val placesScreens get() = system == "nds" || mode == Mode.GBA_PORTRAIT

  private fun showScreens(w: Float, h: Float) {
    val at = screens ?: return
    val places = listOf(DsScreens.UPPER, DsScreens.TOUCH).map { at.get(it) }
    sample?.put(*places.map { RectF(it.x.toFloat(), it.y.toFloat(), it.right().toFloat(), it.bottom().toFloat()) }.toTypedArray())
    val upper = at.get(DsScreens.UPPER)
    words?.place(upper.x, upper.y, upper.w, upper.h())
    subtitles?.moved()
    if (!started) return
    LibretroDroidSession.screens = places.flatMap { r ->
      listOf((r.x / w).toFloat(), (r.y / h).toFloat(), (r.w / w).toFloat(), (r.h() / h).toFloat())
    }.toFloatArray()
  }

  /** The two DS screens where the app puts them. */
  private fun dsScreens(w: Float, h: Float): DsScreens {
    if (mode == Mode.DS_LANDSCAPE) {
      // Big screen + small one at its left, centred in height (16:9), against
      // the left edge: buttons above and under the small screen and in the band on the right.
      // That band must hold the X/Y/A/B diamond: on narrow phones the game
      // gets a little smaller rather than going under the buttons.
      val s = h / 380f
      val frame = minOf(h * 16f / 9f, w - DS_RIGHT_BAND * s, w)
      val top = dsTop(frame, h)
      return DsScreens(w.toDouble(), h.toDouble(), s.toDouble(), 0.0).apply {
        setHome(DsScreens.UPPER, frame / 4.0, top.toDouble(), frame * 0.75)
        setHome(DsScreens.TOUCH, 0.0, top + frame * 3.0 / 16, frame / 4.0)
      }
    }
    // One above the other, between the camera and the buttons.
    val at = dsUpright(w, h)
    return DsScreens(w.toDouble(), h.toDouble(), w / 380.0, cutoutTop().toDouble()).apply {
      setHome(DsScreens.UPPER, at.left.toDouble(), at.top.toDouble(), at.width().toDouble())
      setHome(DsScreens.TOUCH, at.left.toDouble(), at.centerY().toDouble(), at.width().toDouble())
    }
  }

  /**
   * On a screen less wide than usual (16:9, tablets) the picture is lower, and
   * so is the touch screen: L, SELECT and the swap button need room above it.
   */
  private fun dsTop(frame: Float, h: Float): Float {
    val fh = frame * 9f / 16f
    return (DS_ABOVE_TOUCH * h / 380f - fh / 3f).coerceIn(0f, maxOf(0f, h - fh))
  }

  /**
   * The two DS screens in portrait, as wide as the phone, in the middle of the
   * room above the buttons and never under the camera (the cutout). Where there
   * is a cutout and little room (18:9), they get slightly smaller rather than
   * going under L and R; on shorter screens they cover them, as they always did.
   */
  private fun dsUpright(w: Float, h: Float): RectF {
    val cutout = cutoutTop().toFloat()
    val buttons = h - (780f - DS_BUTTONS_TOP) * w / 380f
    val full = minOf(w, (h - cutout) / 1.5f)
    val fitting = (buttons - cutout) / 1.5f
    val frame = if (cutout > 0f && fitting >= full * DS_SMALLEST) minOf(full, fitting) else full
    val top = maxOf(cutout, (buttons - frame * 1.5f) / 2f)
    return RectF((w - frame) / 2f, top, (w + frame) / 2f, top + frame * 1.5f)
  }

  /** Height of the camera or notch at the top of the game view, 0 without one. */
  private fun cutoutTop(): Int =
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) root.rootWindowInsets?.displayCutout?.safeInsetTop ?: 0 else 0

  private fun buildControls(w: Float, h: Float) {
    overlay.removeAllViews()
    placed.clear()
    // Sizes from the approved layout, drawn for a 380 px tall landscape
    // screen (or 380 px wide portrait one), scaled to this phone.
    when (mode) {
      Mode.GBA -> {
        val s = h / 380f
        // Thumb buttons in the lower half: easier to hold the phone.
        val left = { x: Float -> x * s }
        val right = { x: Float, size: Float -> w - (x + size) * s }
        button("L", KeyEvent.KEYCODE_BUTTON_L1, left(14f), 14 * s, 96 * s, 32 * s, square = true)
        button("R", KeyEvent.KEYCODE_BUTTON_R1, right(14f, 96f), 14 * s, 96 * s, 32 * s, square = true)
        dpad(left(14f), 198 * s, 102 * s)
        button("A", KeyEvent.KEYCODE_BUTTON_A, right(12f, 54f), 194 * s, 54 * s, 54 * s)
        button("B", KeyEvent.KEYCODE_BUTTON_B, right(64f, 54f), 250 * s, 54 * s, 54 * s)
        button("SELECT", KeyEvent.KEYCODE_BUTTON_SELECT, left(18f), 332 * s, 90 * s, 28 * s, square = true)
        button("START", KeyEvent.KEYCODE_BUTTON_START, right(18f, 90f), 332 * s, 90 * s, 28 * s, square = true)
      }
      Mode.GBA_PORTRAIT -> {
        // Under the picture, where a DS game has them upright; A and B bigger, as sideways.
        val s = w / 380f
        val y = { top: Float -> h - (780f - top) * s }
        val right = { x: Float, size: Float -> w - (x + size) * s }
        button("L", KeyEvent.KEYCODE_BUTTON_L1, 14 * s, y(DS_BUTTONS_TOP), 84 * s, 30 * s, square = true)
        button("R", KeyEvent.KEYCODE_BUTTON_R1, right(14f, 84f), y(DS_BUTTONS_TOP), 84 * s, 30 * s, square = true)
        dpad(24 * s, y(626f), 120 * s)
        button("A", KeyEvent.KEYCODE_BUTTON_A, right(18f, 56f), y(640f), 56 * s, 56 * s)
        button("B", KeyEvent.KEYCODE_BUTTON_B, right(70f, 56f), y(690f), 56 * s, 56 * s)
        button("SELECT", KeyEvent.KEYCODE_BUTTON_SELECT, 132 * s, y(722f), 54 * s, 24 * s, square = true)
        button("START", KeyEvent.KEYCODE_BUTTON_START, 194 * s, y(722f), 54 * s, 24 * s, square = true)
      }
      Mode.DS_PORTRAIT -> {
        val s = w / 380f
        // y measured from the bottom of a 780 px tall screen.
        val y = { top: Float -> h - (780f - top) * s }
        val right = { x: Float, size: Float -> w - (x + size) * s }
        button("L", KeyEvent.KEYCODE_BUTTON_L1, 14 * s, y(DS_BUTTONS_TOP), 84 * s, 30 * s, square = true)
        button("R", KeyEvent.KEYCODE_BUTTON_R1, right(14f, 84f), y(DS_BUTTONS_TOP), 84 * s, 30 * s, square = true)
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
        // The touch screen sits in the middle third of the game's left
        // column (melonDS "flipped large screen"): shoulder buttons, SELECT
        // and the swap button above it, the d-pad below it, where the thumb is.
        val frame = minOf(h * 16f / 9f, w - DS_RIGHT_BAND * s, w)
        val fh = frame * 9f / 16f
        val top = dsTop(frame, h)
        val column = frame / 4f
        button("L", KeyEvent.KEYCODE_BUTTON_L1, 14 * s, 12 * s, 96 * s, 30 * s, square = true)
        button("R", KeyEvent.KEYCODE_BUTTON_R1, right(14f, 96f), 12 * s, 96 * s, 30 * s, square = true)
        button("SELECT", KeyEvent.KEYCODE_BUTTON_SELECT, 18 * s, 50 * s, 90 * s, 26 * s, square = true)
        button("START", KeyEvent.KEYCODE_BUTTON_START, right(18f, 90f), 50 * s, 90 * s, 26 * s, square = true)
        val row = top + fh / 3f - 36 * s
        if (column >= DS_QUICK_COLUMN * s) {
          // The quick state beside L and R, as far from them as the picture allows.
          val x = (minOf(column, w - frame) - 41 * s).coerceIn(114 * s, 120 * s)
          swapButton(5 * s, row, column - 10 * s, 30 * s)
          menuButton(w - 90 * s, 92 * s, s)
          quickButtons(x, w - x - 40 * s, 12 * s, 40 * s, 30 * s)
        } else {
          // Shorter screens (16:9, tablets) have the picture there: at the two
          // edges, in the row of the swap button, which starts after the first.
          swapButton(60 * s, row, maxOf(40 * s, column - 65 * s), 30 * s)
          menuButton(w - 90 * s, row, s)
          quickButtons(14 * s, w - 54 * s, row, 40 * s, 30 * s)
        }
        val padTop = minOf(top + fh * 2f / 3f + 11 * s, h - 110 * s)
        dpad(22 * s, padTop, 102 * s)
        // Compact diamond (40) so it fits in the band at the right of the
        // game, level with the d-pad.
        val dy = padTop - 20 * s
        button("X", KeyEvent.KEYCODE_BUTTON_X, right(52f, 40f), dy, 40 * s, 40 * s)
        button("Y", KeyEvent.KEYCODE_BUTTON_Y, right(96f, 40f), dy + 42 * s, 40 * s, 40 * s)
        button("A", KeyEvent.KEYCODE_BUTTON_A, right(8f, 40f), dy + 42 * s, 40 * s, 40 * s)
        button("B", KeyEvent.KEYCODE_BUTTON_B, right(52f, 40f), dy + 84 * s, 40 * s, 40 * s)
      }
    }
    // Away from the buttons pressed all the time.
    when (mode) {
      Mode.GBA -> speedButton(w - 92 * h / 380f, 60 * h / 380f, h / 380f, 60f)
      Mode.GBA_PORTRAIT, Mode.DS_PORTRAIT -> speedButton(162 * w / 380f, h - 140 * w / 380f, w / 380f, 56f)
      Mode.DS_LANDSCAPE -> speedButton(w - 105 * h / 380f, 136 * h / 380f, h / 380f, 60f)
    }
    // The menu where the iPhone has it (the Back gesture opens it too), and the two
    // of the quick state at the outer edges, far from the buttons pressed without looking.
    when (mode) {
      Mode.GBA -> {
        val s = h / 380f
        menuButton(w / 2 - 15 * s, 4 * s, s)
        quickButtons(14 * s, w - 58 * s, 104 * s, 44 * s, 40 * s)
      }
      Mode.GBA_PORTRAIT, Mode.DS_PORTRAIT -> {
        val s = w / 380f
        val y = h - (780f - DS_BUTTONS_TOP) * s
        menuButton(w / 2 - 15 * s, y, s)
        quickButtons(106 * s, w - 146 * s, y, 40 * s, 30 * s)
      }
      Mode.DS_LANDSCAPE -> {} // above, with the swap button
    }
    putButtons(w, h, if (mode == Mode.DS_PORTRAIT || mode == Mode.GBA_PORTRAIT) w / 380f else h / 380f)
  }

  private class Placed(val id: String, val view: GamepadButton, val x: Float, val y: Float, val width: Float, val height: Float)
  private val placed = mutableListOf<Placed>()

  private fun padKind() = when (mode) {
    Mode.GBA -> PadStore.GBA
    Mode.GBA_PORTRAIT -> PadStore.GBA_PORTRAIT
    Mode.DS_PORTRAIT -> PadStore.DS_PORTRAIT
    Mode.DS_LANDSCAPE -> PadStore.DS_LANDSCAPE
  }

  /** The buttons of buildControls on the screen: there, or where the player moved them. */
  private fun putButtons(w: Float, h: Float, unit: Float) {
    val home = PadLayout(w.toDouble(), h.toDouble(), unit.toDouble())
    for (b in placed) {
      home.add(b.id, b.x.toDouble(), b.y.toDouble(), b.width.toDouble(), b.height.toDouble(), b.id == PadLayout.MENU || (b.id.length == 1 && b.id in "ABXY"))
    }
    padHome = home
    val saved = padStore.load(padKind())
    home.load(saved)
    // Where the player had moved another button before there was this one: the
    // menu has the speed too, and "Button layout" shows both to part them.
    // The same for the menu button and the two of the quick state, newer still.
    val over = if (saved.isEmpty()) emptySet<String>() else home.clashes().flatMap { it.split('|') }.toSet()
    for (b in placed) {
      if (b.id in ADDED && b.id in over) continue
      val k = home.key(b.id)
      if (saved.isEmpty()) {
        put(b.view, b.x, b.y, b.width, b.height)
      } else {
        if (b.view !is GamepadDPad) b.view.setTextScale(k.size / 100f)
        put(b.view, (k.x - k.w / 2).toFloat(), (k.y - k.h / 2).toFloat(), k.w.toFloat(), k.h.toFloat())
      }
    }
    showSpeed()
    overlay.visibility = if (padEditor == null && !padHidden) View.VISIBLE else View.INVISIBLE
  }

  /**
   * The on-screen buttons go away at the first press on a controller and come
   * back at a touch, as in RPG Maker games. Not at a touch on the DS touch
   * screen: that one is for the game ([onScreenTouch]).
   */
  private fun hidePad(hide: Boolean) {
    if (hide == padHidden || leaving || padEditor != null) return
    padHidden = hide
    Log.i(TAG, "buttons on the screen: ${if (hide) "hidden" else "shown"}")
    overlay.animate().cancel()
    if (hide) {
      // Invisible at the end, and not only see-through: it must not take the touches for the game.
      overlay.animate().alpha(0f).setDuration(PAD_FADE_MS).withEndAction { if (padHidden) overlay.visibility = View.INVISIBLE }
    } else {
      overlay.visibility = View.VISIBLE
      // Android works out what lies over the game's surface only at a layout: after one
      // made while the buttons were away (the phone turned) they would work but not be seen.
      overlay.requestLayout()
      overlay.animate().alpha(1f).setDuration(PAD_FADE_MS)
    }
    // Sideways a GBA picture is as big as the buttons let it be. The DS screens
    // stay: the touch screen must not move while the player plays on it.
    if (mode == Mode.GBA) showPicture(root.width.toFloat(), root.height.toFloat())
  }

  private val inputs get() = getSystemService(INPUT_SERVICE) as InputManager
  /** A controller that goes away (battery, out of reach) leaves the player with the buttons on the screen. */
  private val controllers = object : InputManager.InputDeviceListener {
    override fun onInputDeviceAdded(id: Int) {}
    override fun onInputDeviceChanged(id: Int) {}
    override fun onInputDeviceRemoved(id: Int) {
      val left = InputDevice.getDeviceIds().any { InputDevice.getDevice(it)?.run { !isVirtual && supportsSource(InputDevice.SOURCE_GAMEPAD) } == true }
      if (!left) hidePad(false)
    }
  }

  private fun openPadEditor() {
    if (padHome == null) return
    hidePad(false)
    val editor = PadEditor(this) {
      padEditor = null
      if (setup) {
        // Back to the Settings.
        finish()
      } else {
        menuOpen = false
        relayout()
        if (!isFinishing && !leaving) {
          setRunning(true)
          hideSystemBars()
        }
      }
    }
    padEditor = editor
    overlay.visibility = View.INVISIBLE
    root.addView(editor, FrameLayout.LayoutParams(-1, -1))
    showIn(editor, root.width.toFloat(), root.height.toFloat())
    if (setup) {
      editor.setPicture(sample?.picture())
    } else if (placesScreens) scope.launch {
      try {
        editor.setPicture(LibretroDroidSession.takeScreenshot(PICTURE_MAX, PICTURE_MAX))
      } catch (e: Throwable) {
        Log.w(TAG, "No picture of the game for the layout page", e)
      }
    }
  }

  private fun askRestoreButtons() {
    show(
      AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert)
        .setTitle(if (system == "nds") R.string.pad_screens_restore_ask else if (placesScreens) R.string.pad_screen_restore_ask else R.string.pad_restore_ask)
        .setPositiveButton(R.string.pad_restore) { _, _ ->
          padStore.save(padKind(), "")
          padStore.save(PadStore.screens(padKind()), "")
          relayout()
          toast(getString(if (system == "nds") R.string.pad_screens_all_restored else if (placesScreens) R.string.pad_screen_all_restored else R.string.pad_restored))
        }
        .setNegativeButton(R.string.emu_cancel, null),
    )
  }

  private fun put(v: View, x: Float, y: Float, width: Float, height: Float) {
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
    placed.add(Placed(label, b, x, y, width, height))
  }

  private fun dpad(x: Float, y: Float, size: Float) {
    val d = GamepadDPad(this)
    d.setBackgroundResource(R.drawable.gamepad_dpad_back)
    d.setForegroundResource(R.drawable.gamepad_dpad_front)
    d.setOnKeyDownListener { k -> LibretroDroidSession.sendKeyEvent(KeyEvent.ACTION_DOWN, k) }
    d.setOnKeyUpListener { k -> LibretroDroidSession.sendKeyEvent(KeyEvent.ACTION_UP, k) }
    placed.add(Placed(PadLayout.DPAD, d, x, y, size, size))
  }

  private fun swapButton(x: Float, y: Float, width: Float, height: Float) {
    val b = GamepadButton(this)
    b.setBackgroundResource(R.drawable.gamepad_button_square)
    b.setForegroundText("⇄")
    b.setOnKeyUpListener { swapScreens() }
    placed.add(Placed(PadLayout.SWAP, b, x, y, width, height))
  }

  private fun speedButton(x: Float, y: Float, s: Float, width: Float) {
    val b = GamepadButton(this)
    b.setOnKeyUpListener { changeSpeed(speed % MAX_SPEED + 1) }
    speedView = b
    placed.add(Placed(PadLayout.SPEED, b, x, y, width * s, 26 * s))
  }

  private fun menuButton(x: Float, y: Float, s: Float) {
    val b = GamepadButton(this)
    b.setBackgroundResource(R.drawable.gamepad_button_circle)
    b.setForegroundResource(R.drawable.gamepad_menu)
    b.contentDescription = getString(R.string.emu_menu)
    b.setOnKeyUpListener { openMenu() }
    placed.add(Placed(PadLayout.MENU, b, x, y, 30 * s, 30 * s))
  }

  /** Save at the left and load at the right, unless the player turned them off in the menu. */
  private fun quickButtons(saveX: Float, loadX: Float, y: Float, width: Float, height: Float) {
    if (!quickKeys) return
    for ((id, x) in listOf(PadLayout.SAVE to saveX, PadLayout.LOAD to loadX)) {
      val save = id == PadLayout.SAVE
      val b = GamepadButton(this)
      b.setBackgroundResource(R.drawable.gamepad_button_square)
      b.setForegroundResource(if (save) R.drawable.gamepad_quick_save else R.drawable.gamepad_quick_load)
      b.contentDescription = getString(if (save) R.string.emu_quick_save else R.string.emu_quick_load)
      b.setOnKeyUpListener { if (save) saveState(QUICK) else loadState(QUICK) }
      placed.add(Placed(id, b, x, y, width, height))
    }
  }

  private fun swapScreens() {
    val at = screens ?: return
    at.flip()
    padStore.save(PadStore.screens(padKind()), at.save())
    showScreens(root.width.toFloat(), root.height.toFloat())
  }

  /** The finger came down on the DS touch screen. */
  private var touching = false

  /**
   * DS touch screen. A finger that slides out of it stays at its edge; one that
   * comes down elsewhere does nothing (the core would take the upper screen
   * for the edge of the lower one).
   */
  private fun onScreenTouch(v: View, e: MotionEvent): Boolean {
    if (leaving || v.width == 0 || v.height == 0) return false
    if (system != "nds") {
      if (e.actionMasked == MotionEvent.ACTION_DOWN) hidePad(false)
      return false
    }
    when (e.actionMasked) {
      MotionEvent.ACTION_DOWN, MotionEvent.ACTION_MOVE -> {
        val at = screens?.get(DsScreens.TOUCH) ?: return true
        val px = e.x.toDouble().coerceIn(at.x + 0.5, at.right() - 0.5)
        val py = e.y.toDouble().coerceIn(at.y + 0.5, at.bottom() - 0.5)
        if (e.actionMasked == MotionEvent.ACTION_DOWN) {
          touching = Math.hypot(e.x - px, e.y - py) < 1
          if (!touching) hidePad(false)
        }
        if (!touching) return true
        // Normalized device coordinates, as LibretroDroid's layout expects.
        LibretroDroidSession.sendTouchEvent((px / v.width * 2 - 1).toFloat(), (py / v.height * 2 - 1).toFloat())
      }
      MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
        touching = false
        LibretroDroidSession.sendTouchEvent(-10f, -10f)
      }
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
      // Also the stick and the cross of a controller: Android turns them into these keys.
      // Not the repeats: a touch while one is held would show the buttons for an instant.
      if (event.repeatCount == 0) hidePad(true)
      if (started && !leaving) LibretroDroidSession.sendKeyEvent(KeyEvent.ACTION_DOWN, keyCode)
      return true
    }
    return super.onKeyDown(keyCode, event)
  }

  override fun onKeyUp(keyCode: Int, event: KeyEvent): Boolean {
    if (keyCode != KeyEvent.KEYCODE_BACK && (KeyEvent.isGamepadButton(keyCode) || isDpad(keyCode))) {
      if (started) LibretroDroidSession.sendKeyEvent(KeyEvent.ACTION_UP, keyCode)
      return true
    }
    return super.onKeyUp(keyCode, event)
  }

  private fun isDpad(k: Int) = k == KeyEvent.KEYCODE_DPAD_UP || k == KeyEvent.KEYCODE_DPAD_DOWN ||
    k == KeyEvent.KEYCODE_DPAD_LEFT || k == KeyEvent.KEYCODE_DPAD_RIGHT

  private fun openMenu() {
    padEditor?.let {
      it.back()
      return
    }
    if (menuOpen || !started || leaving) return
    menuOpen = true
    setRunning(false)
    showMainMenu()
  }

  private fun showMainMenu() {
    val items = mutableListOf(
      getString(R.string.emu_continue) to { },
      getString(R.string.emu_save_state) to { showSlots(saving = true) },
      getString(R.string.emu_load_state) to {
        if (LOADABLE.any { stateFile(it).isFile }) showSlots(saving = false) else toast(getString(R.string.emu_no_state))
      },
    )
    if (canUndoLoad && beforeLoadFile.isFile) items.add(getString(R.string.emu_undo_load) to { undoLoad() })
    items.add(getString(R.string.emu_speed, speed) to { pickSpeed() })
    subtitles?.let { s -> items.add(getString(R.string.subtitles) to { show(s.dialog()) }) }
    items.add(cheatsTitle(Cheats.of(gameDir)) to { showCheats() })
    items.add(
      (if (filter == PictureFilter.NONE) getString(R.string.emu_filter) else getString(R.string.emu_filter_on, getString(filter.title))) to { pickFilter() }
    )
    if (mode == Mode.DS_LANDSCAPE) items.add(getString(R.string.emu_swap_screens) to { swapScreens() })
    if (packageManager.hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN)) {
      val ds = placesScreens
      items.add(getString(if (ds) R.string.pad_screens_title else R.string.pad_title) to { openPadEditor() })
      if (padStore.isChanged(padKind()) || (ds && padStore.isChanged(PadStore.screens(padKind())))) {
        items.add(getString(if (ds) R.string.pad_screens_restore_menu else R.string.pad_restore_menu) to { askRestoreButtons() })
      }
      items.add(getString(if (quickKeys) R.string.emu_quick_keys_on else R.string.emu_quick_keys_off) to {
        getSharedPreferences("handheld", MODE_PRIVATE).edit().putBoolean("quick-keys", !quickKeys).apply()
        relayout()
      })
    }
    items.add(getString(R.string.emu_restart) to { confirmRestart() })
    items.add(getString(R.string.report_problem) to { reportProblem() })
    items.add(getString(R.string.back_to_library) to { exitGame() })
    show(
      AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert)
        .setTitle(intent.getStringExtra(EXTRA_TITLE) ?: "")
        .setItems(items.map { it.first }.toTypedArray()) { _, which -> items[which].second() },
    )
  }

  private fun pickSpeed() {
    val names = (1..MAX_SPEED).map { if (it == 1) getString(R.string.emu_speed_normal, it) else "${it}x" }
    show(
      AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert)
        .setTitle(R.string.emu_speed_title)
        .setSingleChoiceItems(names.toTypedArray(), speed - 1) { d, which ->
          changeSpeed(which + 1)
          d.dismiss()
        }
        .setNegativeButton(R.string.emu_cancel, null),
    )
  }

  /**
   * The picture filter, each with a few words on what it does. A touch shows it
   * at once on the game behind, which stays bright, and the list stays open to
   * try another.
   */
  private fun pickFilter() {
    val d = PictureFilter.dialog(this, filter, ::changeFilter)
    show(d)
    PictureFilter.aside(d, root.width, root.height)
  }

  private fun changeFilter(to: PictureFilter) {
    if (to == filter) return
    filter = to
    PictureFilter.choose(this, to)
    LibretroDroidSession.setShader(to.shader(system))
    Log.i(TAG, "filter ${to.id}")
  }

  // ---------------------------------------------------------------- cheats

  private val gameDir get() = File(intent.getStringExtra(EXTRA_GAME_PATH)!!)

  private fun cheatsTitle(cheats: Cheats) =
    if (cheats.on() > 0) getString(R.string.emu_cheats, cheats.on()) else getString(R.string.emu_cheats_title)

  /** The player's cheats, to turn on and off: they are written in the Library. */
  private fun showCheats() {
    val cheats = Cheats.of(gameDir)
    val dp = resources.displayMetrics.density
    val rows = LinearLayout(this).apply {
      orientation = LinearLayout.VERTICAL
      setPadding((24 * dp).toInt(), (8 * dp).toInt(), (24 * dp).toInt(), 0)
    }
    lateinit var d: AlertDialog
    cheats.list.forEachIndexed { index, cheat ->
      rows.addView(Switch(this).apply {
        text = cheat.name
        isChecked = cheat.on
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f)
        minHeight = (52 * dp).toInt()
        setOnCheckedChangeListener { v, on ->
          val now = Cheats.of(gameDir)
          if (now.list.getOrNull(index)?.on != !on) return@setOnCheckedChangeListener
          if (on && !now.accepted) {
            d.dismiss()
            warnCheats(index)
          } else {
            turnCheat(index, on, copyFirst = false) { ok ->
              if (ok) d.setTitle(cheatsTitle(Cheats.of(gameDir))) else v.isChecked = !on
            }
          }
        }
      }, LinearLayout.LayoutParams(-1, -2))
    }
    rows.addView(TextView(this).apply {
      setText(if (cheats.list.isEmpty()) R.string.emu_cheats_none else R.string.emu_cheats_note)
      setTextColor(0xFFB9B0E0.toInt())
      setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
      setPadding(0, (12 * dp).toInt(), 0, (8 * dp).toInt())
    })
    d = AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert)
      .setTitle(cheatsTitle(cheats))
      .setView(ScrollView(this).apply { addView(rows) })
      .setPositiveButton(R.string.emu_cheats_back, null)
      .create()
    show(d)
  }

  /** Once for each game: what a cheat can do, and a copy of the save as it is. */
  private fun warnCheats(index: Int) {
    show(
      AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert)
        .setTitle(R.string.emu_cheats_warn_title)
        .setMessage(R.string.emu_cheats_warn_body)
        .setNegativeButton(R.string.emu_cancel) { _, _ -> showCheats() }
        .setPositiveButton(R.string.emu_cheats_warn_go) { _, _ ->
          turnCheat(index, true, copyFirst = true) { ok ->
            if (ok) toast(getString(R.string.emu_cheats_on, Cheats.of(gameDir).on()))
          }
        },
    )
  }

  /** One at a time: each starts from the list the one before left. */
  private val cheatsLock = Mutex()

  /** In the file first, then in the game. */
  private fun turnCheat(index: Int, on: Boolean, copyFirst: Boolean, done: (Boolean) -> Unit) {
    scope.launch {
      val ok = try {
        cheatsLock.withLock {
          val sram = if (copyFirst) LibretroDroidSession.serializeSRAM() else ByteArray(0)
          val now = withContext(Dispatchers.IO) {
            if (copyFirst) {
              if (sram.isNotEmpty() && !isWriting(sram)) writeIfChanged(sramFile, sram)
              GameSaves.of(this@HandheldActivity, gameDir).snapshot()
            }
            val before = Cheats.of(gameDir)
            if (before.list[index].on == on) before else before.turned(index).also { Cheats.write(gameDir, it.text()) }
          }
          applyCheats(now)
        }
        true
      } catch (e: Throwable) {
        Log.e(TAG, "Cheat not changed", e)
        toast(getString(R.string.emu_cheats_error))
        false
      }
      done(ok)
    }
  }

  private suspend fun applyCheats(cheats: Cheats) {
    LibretroDroidSession.setCheats(cheats.list.filter { it.on }.map { it.line() })
    Log.i(TAG, "cheats on: ${cheats.on()}")
  }

  /**
   * Shows [builder]'s dialog as the menu's current step. The game goes on
   * only when the last step closes without opening another one.
   */
  private fun show(builder: AlertDialog.Builder) = show(builder.create())

  private fun show(d: Dialog) {
    d.setOnDismissListener {
      if (dialog === d) dialog = null
      handler.post {
        if (dialog == null && menuOpen && padEditor == null) {
          menuOpen = false
          if (!isFinishing && !leaving) {
            setRunning(true)
            hideSystemBars()
          }
        }
      }
    }
    dialog = d
    d.show()
  }

  /** The 3 slots, with picture and time: pick one to save into or to load. */
  private fun showSlots(saving: Boolean) {
    val dp = resources.displayMetrics.density
    val landscape = resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
    val row = LinearLayout(this).apply {
      orientation = if (landscape) LinearLayout.HORIZONTAL else LinearLayout.VERTICAL
      setPadding((16 * dp).toInt(), (8 * dp).toInt(), (16 * dp).toInt(), 0)
    }
    lateinit var d: AlertDialog
    // To load: also the quick state of the two buttons and the one before it, when there are.
    val shown = if (saving) (1..SLOTS).toList() else QUICKS.filter { stateFile(it).isFile } + (1..SLOTS)
    // More than fit: sideways they slide, the quick ones first; upright the list scrolls.
    val many = shown.size > SLOTS
    for (slot in shown) {
      val file = stateFile(slot)
      val full = file.isFile
      val enabled = saving || full
      val card = LinearLayout(this).apply {
        orientation = if (landscape) LinearLayout.VERTICAL else LinearLayout.HORIZONTAL
        gravity = if (landscape) Gravity.START else Gravity.CENTER_VERTICAL
        val pad = (10 * dp).toInt()
        setPadding(pad, pad, pad, pad)
        background = GradientDrawable().apply {
          cornerRadius = 14 * dp
          setColor(if (enabled) 0xFF261B57.toInt() else 0xFF1B1340.toInt())
          setStroke((2 * dp).toInt(), if (enabled) 0xFF7A62F0.toInt() else 0xFF33266E.toInt())
        }
        alpha = if (enabled) 1f else 0.45f
        isEnabled = enabled
      }
      val thumb = ImageView(this).apply {
        scaleType = ImageView.ScaleType.FIT_CENTER
        background = GradientDrawable().apply {
          cornerRadius = 8 * dp
          setColor(0xFF0F0A24.toInt())
        }
        clipToOutline = true
        val bmp = if (full) thumbFile(slot).takeIf { it.isFile }?.let { BitmapFactory.decodeFile(it.path) } else null
        if (bmp != null) setImageBitmap(bmp)
      }
      val tw = (if (landscape) 132 else 96) * dp
      card.addView(thumb, LinearLayout.LayoutParams(tw.toInt(), (tw * 2 / 3).toInt()))
      val texts = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        if (landscape) setPadding(0, (6 * dp).toInt(), 0, 0) else setPadding((12 * dp).toInt(), 0, 0, 0)
      }
      texts.addView(TextView(this).apply {
        text = slotName(slot)
        setTextColor(Color.WHITE)
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
        setTypeface(typeface, android.graphics.Typeface.BOLD)
      })
      texts.addView(TextView(this).apply {
        text = if (full) savedAt(file.lastModified()) else getString(R.string.emu_slot_empty)
        setTextColor(0xFFB9B0E0.toInt())
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
      })
      card.addView(texts)
      if (enabled) {
        card.setOnClickListener {
          d.dismiss()
          if (!saving) loadState(slot)
          else if (full) confirmReplace(slot)
          else saveState(slot)
        }
      }
      val lp = if (!landscape) LinearLayout.LayoutParams(-1, -2) else if (many) LinearLayout.LayoutParams(-2, -2) else LinearLayout.LayoutParams(0, -2, 1f)
      val gap = (6 * dp).toInt()
      lp.setMargins(gap, gap, gap, gap)
      row.addView(card, lp)
    }
    val builder = AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert)
      .setTitle(getString(if (saving) R.string.emu_slot_save_title else R.string.emu_slot_load_title))
      .setView(if (!landscape) ScrollView(this).apply { addView(row) } else if (many) HorizontalScrollView(this).apply { addView(row) } else row)
      .setNegativeButton(R.string.emu_cancel) { _, _ -> showMainMenu() }
    d = builder.create()
    show(d)
  }

  private fun confirmReplace(slot: Int) {
    show(
      AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert)
        .setTitle(getString(R.string.emu_slot_replace_title, slot))
        .setMessage(R.string.emu_slot_replace_body)
        .setNegativeButton(R.string.emu_cancel) { _, _ -> showSlots(saving = true) }
        .setPositiveButton(R.string.emu_slot_replace) { _, _ -> saveState(slot) },
    )
  }

  /** "today 09:12" or the date and time, in the phone's language and clock. */
  private fun savedAt(time: Long): String {
    val clock = DateUtils.formatDateTime(this, time, DateUtils.FORMAT_SHOW_TIME)
    return if (DateUtils.isToday(time)) getString(R.string.emu_slot_today, clock)
    else DateUtils.formatDateTime(this, time, DateUtils.FORMAT_SHOW_DATE or DateUtils.FORMAT_ABBREV_MONTH or DateUtils.FORMAT_SHOW_TIME)
  }

  private fun saveState(slot: Int) {
    if (stateBusy || !started || leaving) return
    stateBusy = true
    scope.launch {
      val ok = try {
        val data = LibretroDroidSession.serializeState()
        val shot = try {
          LibretroDroidSession.takeScreenshot(THUMB_MAX, THUMB_MAX)
        } catch (e: Throwable) {
          Log.w(TAG, "No picture for the save state", e)
          null
        }
        withContext(Dispatchers.IO) {
          // The last quick states stay behind the new one: a touch at the wrong moment does not lose the good one.
          if (slot == QUICK) {
            for (older in QUICKS.reversed().dropLast(1)) {
              val newer = older + 1
              if (!stateFile(newer).isFile) continue
              move(stateFile(newer), stateFile(older))
              if (thumbFile(newer).isFile) move(thumbFile(newer), thumbFile(older)) else thumbFile(older).delete()
            }
          }
          CloudSaves.write(stateFile(slot), data)
          val png = thumbFile(slot)
          if (shot != null) {
            val tmp = File(png.path + ".part")
            tmp.outputStream().use { shot.compress(Bitmap.CompressFormat.PNG, 100, it) }
            move(tmp, png)
          } else {
            png.delete()
          }
        }
        true
      } catch (e: Throwable) {
        Log.e(TAG, "Save state failed", e)
        false
      }
      stateBusy = false
      toast(when {
        !ok -> getString(R.string.emu_state_error)
        slot == QUICK -> getString(R.string.emu_quick_saved)
        else -> getString(R.string.emu_state_saved, slot)
      })
    }
  }

  private fun move(from: File, to: File) {
    if (!from.renameTo(to)) { to.delete(); from.renameTo(to) }
  }

  private fun loadState(slot: Int) {
    if (!stateFile(slot).isFile) {
      toast(getString(if (slot == QUICK) R.string.emu_quick_none else R.string.emu_no_state))
      return
    }
    loadFrom(stateFile(slot), when (slot) {
      in QUICKS -> getString(R.string.emu_quick_loaded)
      else -> getString(R.string.emu_state_loaded, slot)
    })
  }

  /** Back to the moment before the last state was loaded. */
  private fun undoLoad() = loadFrom(beforeLoadFile, getString(R.string.emu_load_undone), undo = true)

  private fun loadFrom(file: File, done: String, undo: Boolean = false) {
    if (stateBusy || !started || leaving) return
    stateBusy = true
    scope.launch {
      val ok = try {
        // An older state brings its own cartridge save with it: the one of now stays as a safety copy.
        val sram = LibretroDroidSession.serializeSRAM()
        // And the moment of now stays too, for "Undo the last load".
        val now = if (undo) null else LibretroDroidSession.serializeState()
        val data = withContext(Dispatchers.IO) {
          if (sram.isNotEmpty() && !isWriting(sram)) writeIfChanged(sramFile, sram)
          GameSaves.of(this@HandheldActivity, File(intent.getStringExtra(EXTRA_GAME_PATH)!!)).snapshot()
          val data = file.readBytes()
          if (now != null && now.isNotEmpty()) {
            canUndoLoad = try {
              CloudSaves.write(beforeLoadFile, now)
              true
            } catch (e: IOException) {
              // No room: the state is loaded all the same, without the way back.
              Log.w(TAG, "The moment before the load is not kept", e)
              false
            }
          }
          data
        }
        LibretroDroidSession.unserializeState(data)
      } catch (e: Throwable) {
        Log.e(TAG, "Load state failed", e)
        false
      }
      if (ok && undo) canUndoLoad = false
      stateBusy = false
      toast(if (ok) done else getString(R.string.emu_state_error))
    }
  }

  /**
   * "Report a problem", as in the RPG menu: a report sent when back in the
   * Library, with what helps for a GBA/DS game. Never the ROM or the saves.
   */
  private fun reportProblem() {
    val gamePath = intent.getStringExtra(EXTRA_GAME_PATH) ?: return
    val rom = intent.getStringExtra(EXTRA_ROM)?.let { File(it) }
    val more = JSONObject().apply {
      put("console", system)
      put("core", if (system == "nds") "melonDS DS" else "mGBA")
      put("title", intent.getStringExtra(EXTRA_TITLE) ?: "")
      if (rom != null) {
        put("rom_name", rom.name)
        put("rom_size", rom.length())
      }
      put("layout", mode.name)
      screens?.let { put("screens", it.save()) }
      put("orientation", if (resources.configuration.orientation == Configuration.ORIENTATION_PORTRAIT) "portrait" else "landscape")
      put("screen", "${root.width}x${root.height}")
      put("played_ms", ran())
      put("speed", speed)
      put("filter", filter.id)
      put("cheats_on", Cheats.of(gameDir).on())
      if (speed > 1) put("speed_reached", Math.round(reached * 100) / 100.0)
    }
    scope.launch(Dispatchers.IO) {
      ErrorReports.saveUserReport(this@HandheldActivity, gamePath, more)
      launch(Dispatchers.Main) { Toast.makeText(this@HandheldActivity, R.string.report_saved, Toast.LENGTH_LONG).show() }
    }
  }

  private fun toast(text: String) = Toast.makeText(this, text, Toast.LENGTH_SHORT).show()

  // ---------------------------------------------------------------- resume

  /** Newest cartridge save in the game's folder (ours, or the core's own files), without the ones left half written. */
  private fun newestCartridgeSave(): Long =
    saveDir.listFiles()?.filter {
      it.isFile && !it.name.endsWith(".state") && !it.name.endsWith(".png") && !it.name.endsWith("part")
    }?.maxOfOrNull { it.lastModified() } ?: 0L

  /** At start: goes on from where the player left, unless the game saved after, with the cheats left on. */
  private fun resume() {
    scope.launch {
      val ok = resumeFile.isFile && try {
        val data = withContext(Dispatchers.IO) { ResumePoint.open(resumeFile, sramFile, newestCartridgeSave()) }
        if (data == null) Log.i(TAG, "Resume state older than the cartridge save: starting normally")
        data != null && LibretroDroidSession.unserializeState(data)
      } catch (e: Throwable) {
        Log.e(TAG, "Resume failed", e)
        false
      }
      val cheats = withContext(Dispatchers.IO) { Cheats.of(gameDir) }
      if (cheats.on() > 0) {
        try {
          applyCheats(cheats)
          toast(getString(R.string.emu_cheats_on, cheats.on()))
        } catch (e: Throwable) {
          Log.e(TAG, "Cheats not turned on", e)
        }
      }
      if (ok) toast(getString(R.string.emu_resumed))
    }
  }

  /** When leaving the game: the point to go on from next time. */
  private fun saveResumeNow() {
    if (!started || !resumeChecked) return
    try {
      runBlocking {
        val data = withTimeout(3000) { LibretroDroidSession.serializeState() }
        if (data.isNotEmpty()) CloudSaves.write(resumeFile, ResumePoint.seal(data, sramFile))
      }
    } catch (e: Throwable) {
      Log.e(TAG, "Resume state not saved", e)
    }
  }

  private fun confirmRestart() {
    show(
      AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert)
        .setTitle(R.string.emu_restart_title)
        .setMessage(R.string.emu_restart_body)
        .setNegativeButton(R.string.emu_cancel, null)
        .setPositiveButton(R.string.emu_restart) { _, _ ->
          resumeFile.delete()
          scope.launch {
            try {
              LibretroDroidSession.reset()
            } catch (e: Throwable) {
              Log.e(TAG, "Restart failed", e)
            }
          }
        },
    )
  }

  // ---------------------------------------------------------------- saves

  /** Is the game writing its save right now? [data] is the cartridge's memory. */
  private fun isWriting(data: ByteArray): Boolean {
    val now = ran()
    if (sramSeen?.contentEquals(data) != true) {
      sramSeen = data
      sramChanged = now
      if (!sramWriting) sramSince = now
      sramWriting = true
    } else if (now - sramChanged >= stillMs) {
      sramWriting = false
    }
    return sramWriting && now - sramSince < SAVING_MAX_MS
  }

  /**
   * Writes the cartridge save if the core has one (melonDS DS keeps its own).
   * Half way through a save only the resume point is kept: from there the
   * game finishes it.
   */
  private fun saveSram() {
    if (!started) return
    scope.launch {
      try {
        val data = LibretroDroidSession.serializeSRAM()
        if (data.isNotEmpty() && !isWriting(data)) withContext(Dispatchers.IO) { writeIfChanged(sramFile, data) }
      } catch (e: Throwable) {
        warnNotSaved(e)
      }
    }
  }

  /**
   * A save made in the game reaches the storage within seconds, so a phone that
   * dies does not lose it.
   */
  private fun watchSram() {
    if (!started) return
    scope.launch {
      try {
        val data = LibretroDroidSession.serializeSRAM()
        if (data.isEmpty()) return@launch
        val before = sramWriting
        isWriting(data)
        if ((before || notSaved) && !sramWriting) withContext(Dispatchers.IO) { writeIfChanged(sramFile, data) }
      } catch (e: Throwable) {
        warnNotSaved(e)
      }
    }
  }

  private fun saveSramNow() {
    if (!started) return
    try {
      runBlocking {
        val data = withTimeout(3000) { LibretroDroidSession.serializeSRAM() }
        if (data.isNotEmpty() && !isWriting(data)) writeIfChanged(sramFile, data)
      }
    } catch (e: Throwable) {
      warnNotSaved(e)
    }
  }

  /**
   * The same save written again would look newer than the resume point
   * (closing writes the cartridge save once more): only real changes.
   */
  private fun writeIfChanged(file: File, data: ByteArray) {
    if (file.isFile && file.length() == data.size.toLong() && file.readBytes().contentEquals(data)) return
    // Nothing was ever saved: no file, or it would look like a save.
    if (!file.isFile && data.all { it == data[0] }) return
    SaveRoom.write(file, data, saveRoom)
    if (file == sramFile) notSaved = false
    SaveRoom.keep(saveRoom)
  }

  /** The game believes it has saved: if the storage did not take it, the player must know. */
  private fun warnNotSaved(e: Throwable) {
    Log.e(TAG, "SRAM save failed", e)
    if (e !is IOException || notSaved) return
    notSaved = true
    runOnUiThread { Toast.makeText(this, getString(R.string.emu_not_saved), Toast.LENGTH_LONG).show() }
  }

  /** Back to the Library. A save the game is writing is finished first, without sound. */
  private fun exitGame() {
    if (leaving) return
    leaving = true
    scope.launch {
      try {
        var data = withTimeout(3000) { LibretroDroidSession.serializeSRAM() }
        if (data.isNotEmpty() && isWriting(data)) {
          overlay.removeAllViews()
          overlay.animate().cancel()
          overlay.alpha = 1f
          overlay.visibility = View.VISIBLE
          overlay.addView(finishingLabel(), FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL))
          LibretroDroidSession.audioEnabled = false
          LibretroDroidSession.frameSpeed = 2
          setRunning(true)
          while (isWriting(data)) {
            delay(200)
            data = withTimeout(3000) { LibretroDroidSession.serializeSRAM() }
          }
          setRunning(false)
        }
        while (data.isNotEmpty()) {
          try {
            withContext(Dispatchers.IO) { writeIfChanged(sramFile, data) }
            break
          } catch (e: IOException) {
            Log.e(TAG, "SRAM save failed", e)
            notSaved = true
            if (!askAgain()) break
          }
        }
      } catch (e: Throwable) {
        warnNotSaved(e)
      }
      finish()
    }
  }

  /** Leaving now would lose the last save: the player can make room first (true: try again). */
  private suspend fun askAgain(): Boolean {
    val again = CompletableDeferred<Boolean>()
    AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert)
      .setTitle(R.string.emu_full_title)
      .setMessage(R.string.emu_full_body)
      .setCancelable(false)
      .setPositiveButton(R.string.emu_full_again) { _, _ -> again.complete(true) }
      .setNegativeButton(R.string.emu_full_leave) { _, _ -> again.complete(false) }
      .show()
    return again.await()
  }

  private fun finishingLabel() = TextView(this).apply {
    val dp = resources.displayMetrics.density
    setText(R.string.emu_finishing)
    setTextColor(Color.WHITE)
    textSize = 16f
    setPadding((20 * dp).toInt(), (12 * dp).toInt(), (20 * dp).toInt(), (12 * dp).toInt())
    background = GradientDrawable().apply {
      cornerRadius = 14 * dp
      setColor(0xFF261B57.toInt())
      setStroke((2 * dp).toInt(), 0xFF7CFFC4.toInt())
    }
    translationY = -32 * dp
  }

  // ---------------------------------------------------------------- lifecycle

  override fun onStart() {
    super.onStart()
    // Cloud saves: the app copies them while the game runs.
    if (!setup) com.mkxpz.GameLink.start(this)
  }

  override fun onStop() {
    if (!setup) com.mkxpz.GameLink.stop(this)
    super.onStop()
  }

  override fun onResume() {
    super.onResume()
    hideSystemBars()
    if (started && !menuOpen) setRunning(true)
    handler.postDelayed(autosave, AUTOSAVE_MS)
  }

  override fun onPause() {
    handler.removeCallbacks(autosave)
    if (started) {
      setRunning(false)
      saveSram()
      saveResumeNow()
    }
    super.onPause()
  }

  override fun onDestroy() {
    subtitles?.close()
    (words as? DsWords)?.close()
    inputs.unregisterInputDeviceListener(controllers)
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
      (backCallback as? OnBackInvokedCallback)?.let { onBackInvokedDispatcher.unregisterOnBackInvokedCallback(it) }
    }
    if (started) {
      saveSramNow()
      // Last: newer than the cartridge save just written (the core's own
      // save files, written when it is destroyed, follow within the slack).
      saveResumeNow()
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
    /** How often the words on the screen are read. */
    private const val SUBTITLES_MS = 100L
    private const val TAG = "Retrodex[Handheld]"
    const val EXTRA_GAME_PATH = "gamePath"
    const val EXTRA_SYSTEM = "system"
    const val EXTRA_ROM = "rom"
    const val EXTRA_TITLE = "title"
    const val EXTRA_VARIABLES = "variables"
    const val EXTRA_UPRIGHT = "upright"
    /** No game: only "Button and screen layout", for the system and the orientation of the other extras. */
    const val EXTRA_SETUP = "setup"
    /** Cartridge save in files/saves/<game>/ (raw SRAM, the same as a .sav on PC). */
    const val SRAM_FILE = "game.sav"
    /** Where the player left, kept when leaving the game. */
    const val RESUME_FILE = "resume.state"
    /** A resume state this much older than the cartridge save still counts (both are written on leaving). */
    private const val AUTOSAVE_MS = 3_000L
    private const val SAVING_MAX_MS = 30_000L
    private const val SLOTS = 3
    /** The states of the two buttons on the screen: the last one, which the button loads, and the two before it. */
    private const val QUICK = 0
    private val QUICKS = listOf(0, -1, -2)
    private val LOADABLE = QUICKS + (1..SLOTS)
    /** Buttons newer than the layouts players saved: see putButtons. */
    private val ADDED = setOf(PadLayout.SPEED, PadLayout.MENU, PadLayout.SAVE, PadLayout.LOAD)
    private const val MAX_SPEED = 3
    /** Largest side of a slot's picture, in pixels. */
    private const val THUMB_MAX = 320
    /** The picture of the layout page: two DS screens, twice their size. */
    private const val PICTURE_MAX = 768
    private const val BUTTON_ALPHA = 0.55f
    private const val PAD_FADE_MS = 250L
    /** Width kept free at the right of the DS landscape picture (layout units of 380 = height). */
    private const val DS_RIGHT_BAND = 150f
    /** Top of L and R in DS portrait, on a screen 380 wide and 780 tall (measured from the bottom). */
    private const val DS_BUTTONS_TOP = 584f
    /** The DS screens in portrait never get smaller than this part of their size to make room for the cutout. */
    private const val DS_SMALLEST = 0.9f
    /** Height of L, SELECT and the swap button above the DS touch screen in landscape. */
    private const val DS_ABOVE_TOUCH = 112f
    /** The narrowest DS column in landscape with room for a quick state button beside L. */
    private const val DS_QUICK_COLUMN = 150f
    /** Width kept free on each side of the GBA picture. */
    private const val GBA_SIDE_BAND = 124f
  }
}
