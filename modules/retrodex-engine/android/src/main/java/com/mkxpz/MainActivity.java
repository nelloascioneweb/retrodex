package com.mkxpz;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.app.AlarmManager;
import android.app.AlertDialog;
import android.app.PendingIntent;
import android.app.ProgressDialog;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.ActivityInfo;
import android.content.pm.PackageManager;
import android.view.View;
import android.view.KeyEvent;
import android.view.PixelCopy;
import android.view.MotionEvent;
import android.view.ViewGroup.LayoutParams;
import android.widget.TextView;
import android.widget.LinearLayout;
import android.widget.RelativeLayout;
import android.widget.Toast;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.SystemClock;
import android.os.Vibrator;
import android.os.VibrationEffect;
import android.os.storage.StorageManager;
import android.os.storage.OnObbStateChangeListener;
import android.net.Uri;
import android.util.Log;
import android.util.TypedValue;
import java.util.Locale;
import io.github.nelloascioneweb.retrodex.engine.GameSaves;
import io.github.nelloascioneweb.retrodex.engine.InstalledGames;
import java.util.ArrayList;
import java.util.List;
import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import org.libsdl.app.SDLActivity;
import com.mkxpz.gamepad.DsScreens;
import com.mkxpz.gamepad.Gamepad;
import com.mkxpz.gamepad.GamepadConfig;
import com.mkxpz.gamepad.PadEditor;
import com.mkxpz.gamepad.PadStore;
import com.mkxpz.launcher.SideMenu;
import io.github.nelloascioneweb.retrodex.engine.PictureFilter;
import com.mkxpz.launcher.ArchiveExtractor;
import com.mkxpz.launcher.SaveTransfer;

public class MainActivity extends SDLActivity
{
    // This activity inherits from SDLActivity activity.
    // Put your Java-side stuff here.

    private static final String TAG = "mkxp-z[Activity]";
    // Game files live in the app's own external files directory (e.g.
    // /storage/emulated/0/Android/data/com.mkxpz/files/mkxp-z), which needs no
    // storage permissions and is cleaned up on uninstall. Shared external
    // storage is deliberately not used for game assets.
    private static String GAME_PATH_DEFAULT;
    private static String GAME_PATH;
    private static String OBB_MAIN_FILENAME;
    private static boolean DEBUG = false;

    /** Intent extra (String) with the absolute path of the game folder. */
    public static final String EXTRA_GAME_PATH = "gamePath";
    /** Intent extra (boolean): the player chose to hold the phone upright (Settings, "Games screen"). */
    public static final String EXTRA_UPRIGHT = "upright";

    private static final String PREFS_NAME = "mkxpz_prefs";
    private static final String PREFS_GAME_PATH = "game_path";
    private static final String PREFS_FPS_OVERLAY = "fps_overlay_enabled";
    private static final int REQUEST_LOAD_ARCHIVE = 200;
    private static final int REQUEST_IMPORT_SAVES = 201;
    private static final int REQUEST_EXPORT_SAVES = 202;

    protected boolean mStarted = false;

    protected static Handler mMainHandler;
    protected static StorageManager mStorageManager;
    protected static Vibrator mVibrator;

    protected static TextView tvFps;

    // FPS overlay toggle, read from native code (eventthread.cpp) to decide
    // whether to stream FPS updates into the Java overlay. Set on the UI
    // thread when the user flips the menu switch; read on the native thread.
    // Marked volatile for cross-thread visibility.
    protected static volatile boolean fpsOverlayEnabled = false;

    // In-screen gamepad
    private final Gamepad mGamepad = new Gamepad();
    private Subtitles mSubtitles;
    private boolean mGamepadInvisible = false;
    // Open while the player moves the on-screen buttons.
    private PadEditor mPadEditor;

    // Retrodex: the phone upright. The picture of the game then has a place of
    // its own above the buttons, which the player can move (DsScreens).
    private boolean mUpright = false;
    /** Height of the game's picture for one of width, as the preload says it (RetrodexShape). */
    private double mShape = 0.75;

    // Slide-out launcher menu
    private SideMenu mSideMenu;
    private boolean mEdgeTracking = false;
    private float mEdgeStartRawX = 0f;

    private void runSDLThread()
    {
        if (!mStarted) {
            Log.i(TAG, "Game path: " + GAME_PATH);
        }

        mStarted = true;

        // Run (resume) native SDL thread
        if (mHasMultiWindow) {
            resumeNativeThread();
        }
    }

    OnObbStateChangeListener obbListener = new OnObbStateChangeListener()
    {
        @Override
        public void onObbStateChange(String path, int state)
        {
            super.onObbStateChange(path, state);

            Log.v(TAG, "OBB state of " + path + " changed to " + state);

            switch (state)
            {
                case OnObbStateChangeListener.MOUNTED:
                    String obbPath = mStorageManager.getMountedObbPath(path);
                    Log.v(TAG, "OBB " + path + " is mounted to " + obbPath);
                    GAME_PATH = obbPath;
                    break;

                case OnObbStateChangeListener.UNMOUNTED:
                    Log.v(TAG, "OBB " + path + " is unmounted");
                    GAME_PATH = GAME_PATH_DEFAULT;
                    break;

                default:
                    Log.e(TAG, "Failed to mount OBB " + path + ": Got state " + state);
                    break;
            }

            runSDLThread();
        }
    };

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data)
    {
        if (requestCode == REQUEST_LOAD_ARCHIVE) {
            if (resultCode == RESULT_OK && data != null && data.getData() != null) {
                loadGameArchive(data.getData());
            }
        } else if (requestCode == REQUEST_IMPORT_SAVES) {
            if (resultCode == RESULT_OK && data != null) {
                importSaves(data);
            }
        } else if (requestCode == REQUEST_EXPORT_SAVES) {
            if (resultCode == RESULT_OK && data != null && data.getData() != null) {
                exportSaves(data.getData());
            }
        }
    }

    @Override
    protected void onCreate(Bundle savedInstanceState)
    {
        // Before the window exists: it opens the way it stays.
        mUpright = getIntent() != null && getIntent().getBooleanExtra(EXTRA_UPRIGHT, false);
        if (mUpright)
            setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_PORTRAIT);
        super.onCreate(savedInstanceState);
        ErrorReports.captureStderr(this);

        // If SDL failed to initialize (for example a native library could not
        // be loaded), the SDL bootstrap already shows its own error dialog and
        // leaves the SDL context/surface unset. Don't build the overlay UI on
        // top of that, or we'd crash dereferencing a null context.
        if (mBrokenLibraries) {
            return;
        }

        // Game files live in the app's own external files directory.
        File gameRootBase = getExternalFilesDir(null);
        if (gameRootBase == null)
            gameRootBase = getFilesDir();
        GAME_PATH_DEFAULT = new File(gameRootBase, "mkxp-z").getAbsolutePath();
        GAME_PATH = GAME_PATH_DEFAULT;

        mMainHandler = new Handler(getMainLooper());

        mStorageManager = (StorageManager) getSystemService(STORAGE_SERVICE);
        mVibrator = (Vibrator) getSystemService(Context.VIBRATOR_SERVICE);

        // Get main OBB filepath
        final String obbPrefix = "main"; // "main", "patch"
        final int obbVersion = 1;
        OBB_MAIN_FILENAME = getObbDir() + "/" + obbPrefix + "." + obbVersion + "." + getPackageName() + ".obb";

        // Get Debug flag
        try {
            ActivityInfo actInfo = getPackageManager().getActivityInfo(this.getComponentName(), PackageManager.GET_META_DATA);
            DEBUG = actInfo.metaData.getBoolean("mkxp_debug");
        } catch (PackageManager.NameNotFoundException e) {
            Log.w(TAG, "Failed to set debug flag: " + e);
            e.printStackTrace();
        }

        // Setup in-screen gamepad
        mGamepadInvisible = (isAndroidTV() || isChromebook());
        GamepadConfig gpadConfig = new GamepadConfig();
        mGamepad.init(gpadConfig, mGamepadInvisible, mUpright);
        mGamepad.setOnKeyDownListener(SDLActivity::onNativeKeyDown);
        mGamepad.setOnKeyUpListener(SDLActivity::onNativeKeyUp);

        if (mLayout != null) {
            mGamepad.attachTo(this, mLayout);
            if (mUpright) {
                // Without a surface until its place is known: SDL makes its window
                // on the first one, and a change of size in that moment was lost
                // (the game drawn for the whole screen, and cut).
                mSurface.setVisibility(View.INVISIBLE);
                mLayout.addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> v.post(this::placePicture));
            }
        }

        mMainHandler.post(mReadSpeed);

        // Setup FPS textview (a high-visibility overlay in the top-left corner).
        tvFps = new TextView(this);
        tvFps.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        tvFps.setTextColor(Color.WHITE);
        tvFps.setTypeface(Typeface.DEFAULT_BOLD);
        tvFps.setShadowLayer(2f, 0f, 1f, Color.BLACK);

        GradientDrawable fpsBg = new GradientDrawable();
        fpsBg.setColor(0xCC000000);
        fpsBg.setCornerRadius(dpPx(6));
        tvFps.setBackground(fpsBg);
        tvFps.setPadding(dpPx(10), dpPx(4), dpPx(10), dpPx(4));
        tvFps.setVisibility(View.GONE);

        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT);
        params.setMargins(16, 16, 0, 0);
        tvFps.setLayoutParams(params);

        mLayout.addView(tvFps);

        // Restore a previously loaded game path (survives process restarts).
        SharedPreferences prefs = getSharedPreferences(PREFS_NAME, MODE_PRIVATE);
        String savedGamePath = prefs.getString(PREFS_GAME_PATH, null);
        if (savedGamePath != null && new File(savedGamePath).isDirectory()) {
            GAME_PATH = savedGamePath;
        }

        // Retrodex: the app's library screen passes the game folder to start.
        Intent launchIntent = getIntent();
        String requestedPath = launchIntent != null ? launchIntent.getStringExtra(EXTRA_GAME_PATH) : null;
        if (requestedPath != null && new File(requestedPath).isDirectory()) {
            GAME_PATH = requestedPath;
            persistGamePath(GAME_PATH);
        }

        // Retrodex: Win32API emulation script, loaded by the engine before
        // every game (read from RETRODEX_PRELOAD, see engine patch 0003).
        installPreloadScript();
        installRubyLib();
        installSaveDir();
        installFilter();
        ErrorReports.markGame(this, GAME_PATH);

        // Restore the FPS overlay toggle.
        fpsOverlayEnabled = prefs.getBoolean(PREFS_FPS_OVERLAY, false);

        // Setup the slide-out game launcher menu (on top of the SDL surface).
        mSideMenu = new SideMenu(this, mLayout);
        mSideMenu.setGamePath(GAME_PATH);
        mSideMenu.setFpsOverlayEnabled(fpsOverlayEnabled);
        mSideMenu.setOnFpsOverlayToggleListener(this::setFpsOverlayEnabled);
        mSideMenu.setOnLoadArchiveListener(this::backToLibrary);
        mSideMenu.setOnControlsListener(this::showControls);
        mSideMenu.setOnFilterListener(this::pickFilter);
        mSubtitles = new Subtitles(this, mLayout, mSurface, MainActivity::engineEnv, GAME_PATH);
        mSideMenu.setOnSubtitlesListener(mSubtitles::settings);
        mSideMenu.setFilterTitle(filterTitle());
        mSideMenu.setOnImportSavesListener(this::pickImportSaves);
        mSideMenu.setOnExportSavesListener(this::pickExportSaves);
        mSideMenu.setOnReportProblemListener(this::reportProblem);
        mSideMenu.setPadListener(new SideMenu.PadListener() {
            @Override public void onMoveButtons() { openPadEditor(); }
            @Override public void onRestoreButtons() { askRestoreButtons(); }
            @Override public boolean canRestore()
            {
                PadStore store = new PadStore(MainActivity.this);
                return store.isChanged(mGamepad.kind()) || (mUpright && store.isChanged(PadStore.screens(mGamepad.kind())));
            }
        });
        mSideMenu.setPadTitles(mUpright);

        // Briefly hint at the grab handle on first launch.
        mSideMenu.revealHandle();

        // Retrodex: the Back gesture/button opens and closes this menu. On
        // Android 13+ with predictive back the key never reaches the app, so
        // register a back callback there.
        if (Build.VERSION.SDK_INT >= 33) {
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
                android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT,
                this::toggleSideMenu);
        }
    }

    /** Retrodex: the 1x button shows the speed that the preload says (RetrodexSpeed in win32_wrap.rb). */
    private final Runnable mReadSpeed = new Runnable() {
        @Override public void run()
        {
            if (isFinishing())
                return;
            // While the buttons are being moved the editor has its own picture of them.
            if (mPadEditor == null) {
                mGamepad.setSpeed(engineEnv("RETRODEX_SPEED"));
                readShape();
            }
            mMainHandler.postDelayed(this, 200);
        }
    };

    /**
     * A variable that the game set, or null. Os.getenv would not see it on x86
     * emulators (see setEngineEnv); SDL answers a hint that nobody set with the
     * variable of that name, from the engine's own environment.
     */
    private static String engineEnv(String name)
    {
        try {
            return nativeGetHint(name);
        } catch (UnsatisfiedLinkError e) {
            return null;
        }
    }

    /** Retrodex: the preload opens the page of the controls with F1, as on a computer. */
    private void showControls()
    {
        onNativeKeyDown(KeyEvent.KEYCODE_F1);
        mMainHandler.postDelayed(() -> onNativeKeyUp(KeyEvent.KEYCODE_F1), 100);
    }

    // ------------------------------------------------- the phone upright

    /** SDL asks for the way its window is shaped (wide): the player's choice stays. */
    @Override
    public void setOrientationBis(int w, int h, boolean resizable, String hint)
    {
        if (mUpright)
            setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_PORTRAIT);
        else
            super.setOrientationBis(w, h, resizable, hint);
    }

    /** Upright the picture is wider than high in a phone higher than wide. */
    @Override
    protected boolean surfaceHasOwnShape() { return mUpright; }

    /** The size the game draws at, "512x384", once the preload has said it. */
    private void readShape()
    {
        if (!mUpright)
            return;
        String size = engineEnv("RETRODEX_SIZE");
        int x = size == null ? -1 : size.indexOf('x');
        if (x <= 0)
            return;
        try {
            double w = Integer.parseInt(size.substring(0, x)), h = Integer.parseInt(size.substring(x + 1));
            // Not what no game is: a broken answer would hide the picture.
            if (w < 160 || h < 120 || h / w < 0.3 || h / w > 2 || Math.abs(h / w - mShape) < 0.001)
                return;
            mShape = h / w;
            placePicture();
        } catch (NumberFormatException e) {
            // as before
        }
    }

    /** Height of the camera at the top of the screen, 0 without one. */
    private int cameraBottom()
    {
        if (Build.VERSION.SDK_INT < 28 || mLayout.getRootWindowInsets() == null || mLayout.getRootWindowInsets().getDisplayCutout() == null)
            return 0;
        return mLayout.getRootWindowInsets().getDisplayCutout().getSafeInsetTop();
    }

    /** The picture where the app puts it on this screen; null before the first layout. */
    private DsScreens pictureHome()
    {
        int w = mLayout.getWidth(), h = mLayout.getHeight();
        return w > 0 && h > 0 ? DsScreens.upright(w, h, cameraBottom(), mShape) : null;
    }

    // Longest wait for the screen to turn upright before the picture is shown anyway.
    private static final long TURN_MS = 4000;
    private long mWideSince = 0;

    /**
     * The activity is declared sideways, so its first layout can still be the wide
     * one: a picture shown there gets a small place, and the right one only later,
     * when SDL can already have made its window. Never forever: a tablet or a
     * split screen may refuse to turn.
     */
    private boolean stillTurning()
    {
        if (mSurface.getVisibility() == View.VISIBLE || mLayout.getWidth() <= mLayout.getHeight())
            return false;
        if (Build.VERSION.SDK_INT >= 24 && isInMultiWindowMode())
            return false;
        // From Android 16 a large screen does not turn for an app.
        if (Build.VERSION.SDK_INT >= 36 && getResources().getConfiguration().smallestScreenWidthDp >= 600)
            return false;
        long now = SystemClock.uptimeMillis();
        if (mWideSince == 0) {
            mWideSince = now;
            mLayout.postDelayed(this::placePicture, TURN_MS);
        }
        return now - mWideSince < TURN_MS;
    }

    /** Puts the picture of the game where the app has it upright, or where the player moved it. */
    private void placePicture()
    {
        DsScreens at = mUpright && mSurface != null ? pictureHome() : null;
        if (at == null || stillTurning())
            return;
        at.load(new PadStore(this).load(PadStore.screens(mGamepad.kind())));
        DsScreens.Rect r = at.get(DsScreens.UPPER);
        RelativeLayout.LayoutParams now = (RelativeLayout.LayoutParams) mSurface.getLayoutParams();
        int w = (int) Math.round(r.w), h = (int) Math.round(r.h()), x = (int) Math.round(r.x), y = (int) Math.round(r.y);
        if (now.width != w || now.height != h || now.leftMargin != x || now.topMargin != y) {
            RelativeLayout.LayoutParams lp = new RelativeLayout.LayoutParams(w, h);
            lp.leftMargin = x;
            lp.topMargin = y;
            mSurface.setLayoutParams(lp);
        }
        // Shown only once laid out there: the surface is made at once, with the size
        // the view has in that moment. That layout calls this method again.
        if (mSurface.getVisibility() != View.VISIBLE && !mSurface.isLayoutRequested()) {
            mSurface.setVisibility(View.VISIBLE);
            mSurface.requestFocus();
        }
    }

    /** What the game shows now, for the page where the player moves it. */
    private void takePicture(PadEditor editor)
    {
        if (Build.VERSION.SDK_INT < 24 || mSurface.getWidth() <= 0 || mSurface.getHeight() <= 0)
            return;
        try {
            Bitmap picture = Bitmap.createBitmap(mSurface.getWidth(), mSurface.getHeight(), Bitmap.Config.ARGB_8888);
            PixelCopy.request(mSurface, picture, result -> {
                if (result == PixelCopy.SUCCESS && mPadEditor == editor)
                    editor.setPicture(picture);
            }, mMainHandler);
        } catch (IllegalArgumentException | OutOfMemoryError e) {
            Log.w(TAG, "No picture of the game for the layout page: " + e);
        }
    }

    private void openPadEditor()
    {
        if (mPadEditor != null || mGamepad.homeLayout() == null)
            return;
        mGamepad.setEditing(true);
        mPadEditor = new PadEditor(this, () -> {
            mPadEditor = null;
            mGamepad.setOnHomeChanged(() -> {});
            mGamepad.setEditing(false);
            mGamepad.update();
            mGamepad.showView();
            mGamepadInvisible = false;
            placePicture();
        });
        mLayout.addView(mPadEditor, new RelativeLayout.LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT));
        // Another screen size (a foldable phone): the same buttons on the new one.
        Runnable show = () -> mPadEditor.show(mGamepad.kind(), mGamepad.homeLayout(), mUpright ? pictureHome() : null);
        show.run();
        mGamepad.setOnHomeChanged(show);
        if (mUpright)
            takePicture(mPadEditor);
    }

    private void askRestoreButtons()
    {
        new AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert)
            .setTitle(mUpright ? R.string.pad_screen_restore_ask : R.string.pad_restore_ask)
            .setPositiveButton(R.string.pad_restore, (d, w) -> {
                PadStore store = new PadStore(this);
                store.save(mGamepad.kind(), "");
                if (mUpright)
                    store.save(PadStore.screens(mGamepad.kind()), "");
                mGamepad.update();
                placePicture();
                Toast.makeText(this, mUpright ? R.string.pad_screen_all_restored : R.string.pad_restored, Toast.LENGTH_SHORT).show();
            })
            .setNegativeButton(R.string.emu_cancel, null)
            .show();
    }

    private void toggleSideMenu()
    {
        if (mPadEditor != null) {
            mPadEditor.back();
            return;
        }
        if (mSideMenu == null)
            return;
        if (mSideMenu.isOpen())
            mSideMenu.close();
        else
            mSideMenu.open();
    }

    @Override
    public void onBackPressed()
    {
        toggleSideMenu();
    }

    /**
     * Retrodex: mkxp-z shows Ruby errors in an SDL message box. Keep a copy
     * (with the log) for the error report the app sends later.
     */
    @Override
    public int messageboxShowMessageBox(int flags, String title, String message,
            int[] buttonFlags, int[] buttonIds, String[] buttonTexts, int[] colors)
    {
        ErrorReports.saveEngineMessage(this, GAME_PATH, flags, title, message);
        return super.messageboxShowMessageBox(flags, title, message, buttonFlags, buttonIds, buttonTexts, colors);
    }

    /**
     * Sets a variable for the engine. Os.setenv and SDL's nativeSetenv: on
     * x86 emulators the arm64 engine runs translated, with its own libc and
     * its own environment, so Os.setenv alone does not reach it.
     */
    private static void setEngineEnv(String name, String value) throws android.system.ErrnoException
    {
        android.system.Os.setenv(name, value, true);
        try {
            nativeSetenv(name, value);
        } catch (UnsatisfiedLinkError e) {
            Log.w(TAG, "nativeSetenv not available", e);
        }
    }

    // ---- Retrodex: the picture filter (engine/patches/0017) ----

    private PictureFilter mFilter = PictureFilter.NONE;

    private static native void nativePictureFilter(int kind);

    /** The filter chosen by the player: the engine reads it as it starts. */
    private void installFilter()
    {
        mFilter = PictureFilter.Companion.chosen(this);
        try {
            setEngineEnv("RETRODEX_FILTER", mFilter.getId());
        } catch (android.system.ErrnoException e) {
            Log.w(TAG, "Filter not set", e);
        }
    }

    private String filterTitle()
    {
        return mFilter == PictureFilter.NONE ? getString(R.string.emu_filter)
            : getString(R.string.emu_filter_on, getString(mFilter.getTitle()));
    }

    /** The game goes on behind the list, and shows each filter as it is chosen. */
    private void pickFilter()
    {
        AlertDialog d = PictureFilter.Companion.dialog(this, mFilter, filter -> {
            if (filter == mFilter)
                return;
            mFilter = filter;
            PictureFilter.Companion.choose(this, filter);
            mSideMenu.setFilterTitle(filterTitle());
            try {
                nativePictureFilter(filter.ordinal());
            } catch (UnsatisfiedLinkError e) {
                Log.w(TAG, "The engine has no filters", e);
            }
        });
        d.show();
        PictureFilter.Companion.aside(d, mLayout.getWidth(), mLayout.getHeight());
    }

    /** Name of the preload copy written by the app (see setPreload). */
    public static final String PRELOAD_OTA_NAME = "win32_wrap.ota.rb";

    private void installPreloadScript()
    {
        try {
            File dir = new File(getFilesDir(), "retrodex");
            if (!dir.isDirectory() && !dir.mkdirs())
                throw new IOException("cannot create " + dir);
            // Copy written by the app's JS (setPreload): it comes with EAS
            // Update, so preload fixes reach phones without a new APK.
            File ota = new File(dir, PRELOAD_OTA_NAME);
            if (ota.isFile() && ota.length() > 0) {
                Log.i(TAG, "Retrodex preload from app update: " + ota);
                setEngineEnv("RETRODEX_PRELOAD", ota.getAbsolutePath());
                return;
            }
            File out = new File(dir, "win32_wrap.rb");
            try (InputStream in = getAssets().open("retrodex/win32_wrap.rb");
                 java.io.FileOutputStream os = new java.io.FileOutputStream(out)) {
                byte[] buf = new byte[16384];
                int n;
                while ((n = in.read(buf)) > 0)
                    os.write(buf, 0, n);
            }
            setEngineEnv("RETRODEX_PRELOAD", out.getAbsolutePath());
        } catch (Exception e) {
            Log.w(TAG, "Retrodex preload script not installed", e);
        }
    }

    /**
     * Retrodex: the engine's RbConfig (rbconfig.rb of its Ruby build, an APK
     * asset). The preload adds this folder to Ruby's load path, so
     * require 'rbconfig' works as in any Ruby (rubygems needs it).
     */
    private void installRubyLib()
    {
        try {
            File dir = new File(getFilesDir(), "retrodex/ruby");
            if (!dir.isDirectory() && !dir.mkdirs())
                throw new IOException("cannot create " + dir);
            File out = new File(dir, "rbconfig.rb");
            try (InputStream in = getAssets().open("retrodex/ruby/rbconfig.rb");
                 java.io.FileOutputStream os = new java.io.FileOutputStream(out)) {
                byte[] buf = new byte[16384];
                int n;
                while ((n = in.read(buf)) > 0)
                    os.write(buf, 0, n);
            }
            setEngineEnv("RETRODEX_RUBYLIB", dir.getAbsolutePath());
        } catch (Exception e) {
            Log.w(TAG, "Retrodex Ruby library folder not installed", e);
        }
    }

    /** Retrodex: close the game and bring the app's Library back. */
    /** Retrodex: saves a report asked for by the player (sent when back in the Library). */
    private void reportProblem()
    {
        final String gamePath = GAME_PATH;
        new Thread(() -> {
            ErrorReports.saveUserReport(MainActivity.this, gamePath);
            runOnUiThread(() -> Toast.makeText(MainActivity.this,
                R.string.report_saved, Toast.LENGTH_LONG).show());
        }).start();
    }

    private void backToLibrary()
    {
        ErrorReports.leaving(this);
        Intent library = getPackageManager().getLaunchIntentForPackage(getPackageName());
        if (library != null) {
            library.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_REORDER_TO_FRONT);
            startActivity(library);
        }
        finish();
    }

    @Override
    protected void onStart()
    {
        super.onStart();

        // Retrodex: "players online" counter, while the game is on screen.
        if (hasGame(new File(GAME_PATH))) OnlinePresence.start(this);
        // Cloud saves: the app copies them while the game runs.
        GameLink.start(this);

        if (!mStarted) {
            // Check for main OBB file
            if (new File(OBB_MAIN_FILENAME).exists()) {
                Log.v(TAG, "Main OBB file found, starting with main OBB mount");

                // Try to mount main OBB file
                mStorageManager.mountObb(OBB_MAIN_FILENAME, null, obbListener);
            } else if (hasGame(new File(GAME_PATH))) {
                Log.v(TAG, "Game found in " + GAME_PATH + ", starting");

                // Run from the game directory
                runSDLThread();
            } else {
                Log.v(TAG, "No game found in " + GAME_PATH + ", showing launcher menu");

                // No game yet: let the user load one through the slide-out menu.
                mSideMenu.open();
            }
        } else {
            // onStart: Resume SDL thread
            runSDLThread();
        }
    }

    @Override
    protected void onStop()
    {
        OnlinePresence.stop();
        GameLink.stop(this);
        super.onStop();
    }

    @Override
    protected void onResume()
    {
        super.onResume();
        ErrorReports.shown(this, true);
    }

    @Override
    protected void onPause()
    {
        ErrorReports.shown(this, false);
        super.onPause();
    }

    /** Retrodex: the game's scripts ended without the player leaving it. */
    @Override
    protected void onMainEnded()
    {
        ErrorReports.gameEnded(this, GAME_PATH);
    }

    @Override
    protected void onDestroy()
    {
        ErrorReports.leaving(this);
        OnlinePresence.stop();
        if (mSubtitles != null)
            mSubtitles.close();
        // super.onDestroy() waits for the SDL thread to end, but while the game
        // is still loading its scripts mkxp-z does not read the quit event: the
        // wait never ends, the process stays alive (100% CPU) and the next game
        // started in it freezes. If the clean exit takes too long, end the
        // process (SIGKILL, which the error reports treat as a normal exit).
        Thread watchdog = new Thread(() -> {
            try {
                Thread.sleep(3000);
            } catch (InterruptedException ignored) {
            }
            Log.w(TAG, "Engine did not stop in time, killing the process");
            android.os.Process.killProcess(android.os.Process.myPid());
        }, "retrodex-exit-watchdog");
        watchdog.setDaemon(true);
        watchdog.start();

        super.onDestroy();

        // HACK: Exiting the JVM (process) since Ruby does not like when we
        // try to re-initialize the Ruby VM in mkxp-z (JNI native library)
        // that leads to segmentation fault, even after cleaning up the VM.
        System.exit(0);
    }

    @Override
    public boolean dispatchKeyEvent(KeyEvent evt)
    {
        // Retrodex: Back opens/closes the menu instead of reaching the game.
        if (evt.getKeyCode() == KeyEvent.KEYCODE_BACK) {
            if (evt.getAction() == KeyEvent.ACTION_UP)
                toggleSideMenu();
            return true;
        }

        if (
            evt.getKeyCode() != KeyEvent.KEYCODE_BACK &&
            evt.getKeyCode() != KeyEvent.KEYCODE_VOLUME_UP &&
            evt.getKeyCode() != KeyEvent.KEYCODE_VOLUME_DOWN &&
            evt.getKeyCode() != KeyEvent.KEYCODE_VOLUME_MUTE &&
            evt.getKeyCode() != KeyEvent.KEYCODE_HEADSETHOOK
        ) {
            // Hide gamepad view on key events when visible
            if (!mGamepadInvisible) {
                mGamepad.hideView();
                mGamepadInvisible = true;
            }
        }

        if (mGamepad.processGamepadEvent(evt))
            return true;

        return super.dispatchKeyEvent(evt);
    }

    @Override
    public boolean dispatchTouchEvent(MotionEvent evt)
    {
        // Retrodex: every touch is for the buttons being moved.
        if (mPadEditor != null)
            return super.dispatchTouchEvent(evt);

        // Slide-out menu: a swipe right from the left screen edge opens it.
        handleEdgeSwipe(evt);

        // Show gamepad view on touch when hidden (but not while the menu is open).
        if ((mSideMenu == null || !mSideMenu.isOpen()) && mGamepadInvisible) {
            mGamepad.showView();
            mGamepadInvisible = false;
        }

        return super.dispatchTouchEvent(evt);
    }

    @Override
    public boolean onGenericMotionEvent(MotionEvent evt)
    {
        if (mGamepad.processDPadEvent(evt))
            return true;

        return super.onGenericMotionEvent(evt);
    }

    /**
     * This method is for arguments for launching native mkxp-z.
     *
     * @return arguments for the mkxp-z
     */
    @Override
    protected String[] getArguments()
    {
        String[] args;

        if (DEBUG) {
            // Arguments in Debug mode
            args = new String[] { "debug" };
        } else {
            // Arguments in normal mode
            args = new String[] {};
        }

        return args;
    }

    /**
     * This static method is used in native mkxp-z. (see eventthread.cpp)
     * This method updates text with given FPS count to FPS TextView in Activity.
     */
    @SuppressLint("SetTextI18n")
    @SuppressWarnings("unused")
    private static void updateFPSText(int num)
    {
        if (!fpsOverlayEnabled)
            return;

        mMainHandler.post(() -> {
            tvFps.setText(num + " FPS");
            tvFps.setVisibility(View.VISIBLE);
        });
    }

    /**
     * Applies the FPS overlay toggle (from the slide-out menu) and persists it;
     * the native side (eventthread.cpp) reads {@link #fpsOverlayEnabled} to
     * know whether to stream updates. The overlay becomes visible once the
     * first FPS value arrives (see {@link #updateFPSText}).
     */
    private void setFpsOverlayEnabled(boolean enabled)
    {
        fpsOverlayEnabled = enabled;
        getSharedPreferences(PREFS_NAME, MODE_PRIVATE)
            .edit()
            .putBoolean(PREFS_FPS_OVERLAY, enabled)
            .apply();

        if (!enabled)
            tvFps.setVisibility(View.GONE);
    }

    /**
     * This static method is used in native mkxp-z. (see systemImpl.cpp)
     * This method returns a string of current device locale tag. (e.g. "en_US")
     *
     * @return string of locale tag
     */
    @SuppressWarnings("unused")
    private static String getSystemLanguage()
    {
        return Locale.getDefault().toString();
    }

    /**
     * This static method is used in native mkxp-z. (see android-binding.cpp)
     * This method returns a boolean indicating that the device has a vibrator or not.
     *
     * @return boolean
     */
    @SuppressWarnings("unused")
    private static boolean hasVibrator()
    {
        return mVibrator.hasVibrator();
    }

    /**
     * This static method is used in native mkxp-z. (see android-binding.cpp)
     * This method makes the device vibrate for the given number of milliseconds.
     *
     * @param duration milliseconds duration of vibration
     */
    @SuppressWarnings("unused")
    private static void vibrate(int duration)
    {
        if (duration >= 10000) {
            duration = 10000;
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            mVibrator.vibrate(VibrationEffect.createOneShot(duration, VibrationEffect.EFFECT_HEAVY_CLICK));
        } else {
            mVibrator.vibrate(duration);
        }
    }

    /**
     * This static method is used in native mkxp-z. (see android-binding.cpp)
     * This method turns off the current device vibration.
     */
    @SuppressWarnings("unused")
    private static void vibrateStop()
    {
        mVibrator.cancel();
    }

    /**
     * This static method is used in native mkxp-z. (see android-binding.cpp)
     * This method returns a boolean indicating the app is in multi window mode or not.
     * (Multi-window mode is supported from Android 7.0 Nougat (API 24) and higher.)
     *
     * @param activity current MainActivity instance
     * @return boolean
     */
    @SuppressWarnings("unused")
    private static boolean inMultiWindow(Activity activity)
    {
        return Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && activity.isInMultiWindowMode();
    }

    /**
     * Launches the system file picker so the user can select a game archive.
     */
    private void pickGameArchive()
    {
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType("*/*");
        // .obb files have no standard MIME type, so also allow octet-stream.
        intent.putExtra(Intent.EXTRA_MIME_TYPES, new String[] {
            "application/zip",
            "application/x-zip-compressed",
            "application/octet-stream"
        });
        startActivityForResult(intent, REQUEST_LOAD_ARCHIVE);
    }

    /**
     * Launches the system file picker (multi-select) so the user can choose
     * save files to import into the game folder.
     */
    private void pickImportSaves()
    {
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType("*/*");
        // .rxdata/.rvdata files have no standard MIME type.
        intent.putExtra(Intent.EXTRA_MIME_TYPES, new String[] {
            "application/octet-stream",
            "application/x-rpgmaker"
        });
        intent.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
        startActivityForResult(intent, REQUEST_IMPORT_SAVES);
    }

    /**
     * Launches the system folder picker so the user can choose where to export
     * the game's save files.
     */
    private void pickExportSaves()
    {
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE);
        startActivityForResult(intent, REQUEST_EXPORT_SAVES);
    }

    /**
     * Retrodex: each game keeps its saves in a folder of its own inside
     * files/saves/ (the engine's System.data_directory), see SaveFolders.
     * Without this every game would share the app's files folder and
     * overwrite the others' saves.
     */
    public static File saveDirFor(Context context, String gamePath)
    {
        return new File(new File(context.getFilesDir(), "saves"),
            InstalledGames.saveFolders(context).of(new File(gamePath)));
    }

    /**
     * Retrodex: point the engine at this game's save folder. The first time,
     * saves left in the shared files folder by older builds are moved there.
     */
    private void installSaveDir()
    {
        // Outside the try: with no folder of its own the game would start from
        // zero and save elsewhere. Better that it does not start.
        File saves = saveDirFor(this, GAME_PATH);
        try {
            if (!saves.isDirectory()) {
                if (!saves.mkdirs())
                    throw new IOException("cannot create " + saves);
                File[] old = getFilesDir().listFiles();
                if (old != null) {
                    for (File f : old) {
                        if (f.isFile() && SaveTransfer.isSaveFileName(f.getName())) {
                            File dest = new File(saves, f.getName());
                            if (!f.renameTo(dest))
                                Log.w(TAG, "Could not move old save " + f);
                        }
                    }
                }
            }
            setEngineEnv("RETRODEX_SAVE_DIR", saves.getAbsolutePath());
        } catch (Exception e) {
            Log.w(TAG, "Retrodex save folder not set", e);
        }
    }

    /**
     * Copies the user-selected save documents into the game folder.
     */
    private void importSaves(Intent data)
    {
        final List<Uri> uris = new ArrayList<>();
        if (data.getClipData() != null) {
            for (int i = 0; i < data.getClipData().getItemCount(); i++) {
                Uri uri = data.getClipData().getItemAt(i).getUri();
                if (uri != null)
                    uris.add(uri);
            }
        } else if (data.getData() != null) {
            uris.add(data.getData());
        }

        if (uris.isEmpty())
            return;

        final ProgressDialog dialog = new ProgressDialog(this);
        dialog.setMessage("Importing save data\u2026");
        dialog.setCancelable(false);
        dialog.show();

        final File gameDir = new File(GAME_PATH);

        new Thread(() -> {
            final int imported = SaveTransfer.importUserSaves(MainActivity.this, uris, gameDir).imported.size();

            runOnUiThread(() -> {
                dialog.dismiss();

                if (imported == 0) {
                    Toast.makeText(MainActivity.this,
                        "No save files were imported", Toast.LENGTH_LONG).show();
                } else {
                    Toast.makeText(MainActivity.this,
                        "Imported " + imported + " save file" + (imported == 1 ? "" : "s"),
                        Toast.LENGTH_LONG).show();
                }
            });
        }).start();
    }

    /**
     * Copies the game's save files into the user-selected folder.
     */
    private void exportSaves(Uri treeUri)
    {
        // Keep access to the chosen folder so the exported files stay readable.
        try {
            getContentResolver().takePersistableUriPermission(treeUri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_WRITE_URI_PERMISSION);
        } catch (SecurityException e) {
            Log.w(TAG, "Could not persist access to " + treeUri, e);
        }

        final ProgressDialog dialog = new ProgressDialog(this);
        dialog.setMessage("Exporting save data\u2026");
        dialog.setCancelable(false);
        dialog.show();

        final File gameDir = new File(GAME_PATH);

        new Thread(() -> {
            final List<File> saves = new ArrayList<>(GameSaves.of(MainActivity.this, gameDir).list().values());
            final int total = saves.size();
            final int exported = SaveTransfer.exportFiles(MainActivity.this, treeUri, saves).size();

            runOnUiThread(() -> {
                dialog.dismiss();

                if (total == 0) {
                    Toast.makeText(MainActivity.this,
                        "No save data found to export", Toast.LENGTH_LONG).show();
                } else if (exported < total) {
                    Toast.makeText(MainActivity.this,
                        "Exported " + exported + " of " + total + " save files",
                        Toast.LENGTH_LONG).show();
                } else {
                    Toast.makeText(MainActivity.this,
                        "Exported " + exported + " save file" + (exported == 1 ? "" : "s"),
                        Toast.LENGTH_LONG).show();
                }
            });
        }).start();
    }

    /**
     * Extracts the selected archive into the game folder, then starts (or
     * restarts) the native game.
     */
    private void loadGameArchive(Uri uri)
    {
        final ProgressDialog dialog = new ProgressDialog(this);
        dialog.setMessage("Extracting game archive\u2026");
        dialog.setCancelable(false);
        dialog.show();

        new Thread(() -> {
            boolean success = false;
            String error = null;

            try (InputStream in = getContentResolver().openInputStream(uri)) {
                if (in == null)
                    throw new IOException("Could not open the selected file");

                File destRoot = new File(GAME_PATH_DEFAULT);
                success = ArchiveExtractor.extract(in, destRoot, new ArchiveExtractor.ProgressListener()
                {
                    @Override
                    public void onProgress(String entryName) { }

                    @Override
                    public void onError(String message)
                    {
                        runOnUiThread(() ->
                            Toast.makeText(MainActivity.this, message, Toast.LENGTH_LONG).show());
                    }
                });
            } catch (IOException e) {
                error = e.getMessage();
            }

            final boolean ok = success;
            final String err = error;

            runOnUiThread(() -> {
                dialog.dismiss();

                if (!ok) {
                    Toast.makeText(MainActivity.this, "Failed to extract archive" +
                        (err != null ? ": " + err : ""), Toast.LENGTH_LONG).show();
                    return;
                }

                File gameFolder = findGameFolder(new File(GAME_PATH_DEFAULT));
                if (gameFolder == null) {
                    Toast.makeText(MainActivity.this,
                        "No game found in archive (missing Game.ini / game .ini)", Toast.LENGTH_LONG).show();
                    return;
                }

                GAME_PATH = gameFolder.getAbsolutePath();
                persistGamePath(GAME_PATH);
                mSideMenu.setGamePath(GAME_PATH);

                if (!mStarted) {
                    mSideMenu.close();
                    runSDLThread();
                } else {
                    // Ruby can't be re-initialized in-process, so relaunch.
                    Toast.makeText(MainActivity.this, "Game loaded, restarting\u2026",
                        Toast.LENGTH_SHORT).show();
                    restartApp();
                }
            });
        }).start();
    }

    /**
     * Searches for the directory that actually contains a game, starting from
     * {@code root} and descending into its subdirectories.
     *
     * @return the game folder, or {@code null} if none was found.
     */
    private static File findGameFolder(File root)
    {
        if (findGameIni(root) != null)
            return root;

        File[] children = root.listFiles();
        if (children != null) {
            for (File child : children) {
                if (child.isDirectory()) {
                    File found = findGameFolder(child);
                    if (found != null)
                        return found;
                }
            }
        }
        return null;
    }

    /**
     * @return true when {@code dir} looks like a game folder.
     */
    private static boolean hasGame(File dir)
    {
        return findGameIni(dir) != null;
    }

    /**
     * Locates the game's INI file inside {@code dir}.
     *
     * <p>By default mkxp-z reads {@code Game.ini}, but a game may rename its
     * executable (and therefore its {@code .ini} and {@code .rgssad} files) and
     * declare the new name via the {@code execName} option in its
     * {@code mkxp.json} (e.g. {@code "execName": "Uranium"} makes mkxp-z look
     * for {@code Uranium.ini}).</p>
     *
     * @return the game INI file, or {@code null} if {@code dir} has none.
     */
    private static File findGameIni(File dir)
    {
        if (dir == null || !dir.isDirectory())
            return null;

        File gameIni = new File(dir, "Game.ini");
        if (gameIni.isFile())
            return gameIni;

        String execName = readExecName(new File(dir, "mkxp.json"));
        if (execName != null && !execName.isEmpty()) {
            File ini = new File(dir, execName + ".ini");
            if (ini.isFile())
                return ini;
        }

        return null;
    }

    /**
     * Extracts the {@code execName} value from a game's {@code mkxp.json}.
     *
     * <p>mkxp-z's config file is JSON with {@code //} comments, so rather than
     * parsing it fully we just look for the {@code "execName": "..."} pair.</p>
     *
     * @return the configured executable name, or {@code null} if unset/unreadable.
     */
    private static String readExecName(File mkxpJson)
    {
        if (mkxpJson == null || !mkxpJson.isFile())
            return null;

        StringBuilder sb = new StringBuilder();
        try (FileInputStream in = new FileInputStream(mkxpJson)) {
            byte[] buf = new byte[4096];
            int n;
            while ((n = in.read(buf)) > 0) {
                sb.append(new String(buf, 0, n, StandardCharsets.UTF_8));
            }
        } catch (IOException e) {
            return null;
        }

        Matcher m = Pattern.compile("\"execName\"\\s*:\\s*\"([^\"]+)\"").matcher(sb.toString());
        return m.find() ? m.group(1) : null;
    }

    private void persistGamePath(String path)
    {
        getSharedPreferences(PREFS_NAME, MODE_PRIVATE)
            .edit()
            .putString(PREFS_GAME_PATH, path)
            .apply();
    }

    private int dpPx(int value)
    {
        return (int) (value * getResources().getDisplayMetrics().density);
    }

    /**
     * Exits the process after scheduling a fresh launch, so a newly loaded
     * game can be booted cleanly (the Ruby VM cannot be re-initialized in the
     * running process).
     */
    private void restartApp()
    {
        ErrorReports.leaving(this);
        try {
            Intent intent = new Intent(this, MainActivity.class);
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK);

            int flags = PendingIntent.FLAG_ONE_SHOT;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M)
                flags |= PendingIntent.FLAG_IMMUTABLE;

            PendingIntent pendingIntent = PendingIntent.getActivity(this, 0, intent, flags);

            AlarmManager alarm = (AlarmManager) getSystemService(Context.ALARM_SERVICE);
            alarm.set(AlarmManager.RTC, System.currentTimeMillis() + 250, pendingIntent);
        } catch (Exception e) {
            Log.e(TAG, "Failed to schedule app restart", e);
        }

        System.exit(0);
    }

    private void handleEdgeSwipe(MotionEvent evt)
    {
        if (mSideMenu == null)
            return;

        int action = evt.getActionMasked();
        float density = getResources().getDisplayMetrics().density;
        float edgeWidth = 40f * density;
        float slop = 24f * density;

        if (action == MotionEvent.ACTION_DOWN) {
            if (!mSideMenu.isOpen() && evt.getX() < edgeWidth && !mGamepad.isMovedButtonAt(evt.getX(), evt.getY())) {
                mEdgeTracking = true;
                mEdgeStartRawX = evt.getRawX();
                mSideMenu.revealHandle();
            } else {
                mEdgeTracking = false;
            }
        } else if (mEdgeTracking) {
            if (action == MotionEvent.ACTION_MOVE) {
                if (evt.getRawX() - mEdgeStartRawX > slop) {
                    mEdgeTracking = false;
                    mSideMenu.open();
                }
            } else if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL) {
                mEdgeTracking = false;
            }
        }
    }
}
