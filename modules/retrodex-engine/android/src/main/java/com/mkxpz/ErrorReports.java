package com.mkxpz;

import android.app.ActivityManager;
import android.app.Application;
import android.app.ApplicationExitInfo;
import android.content.Context;
import android.content.SharedPreferences;
import android.os.Build;
import android.os.Process;
import android.util.Log;

import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.Arrays;
import java.util.List;
import java.util.UUID;

/**
 * Retrodex: error reports kept on the phone until the app sends them
 * (see src/lib/error-report.ts). Each report is one JSON file in
 * filesDir/retrodex/reports. Nothing here touches the network.
 *
 * Sources: the engine's error dialogs (Ruby exceptions shown by mkxp-z),
 * abnormal process exits read from ApplicationExitInfo at the next start
 * (native crashes, ANRs, signals), and JS errors saved by the app.
 */
public final class ErrorReports {
    private static final String TAG = "RetrodexReports";
    private static final int MAX_FILES = 30;
    private static final int MAX_LOG_CHARS = 60000;
    private static final String PREFS = "retrodex_reports";
    private static final String PREF_LAST_EXIT = "last_exit_ts";
    private static final String GAME_FILE = ".engine-game";
    /** What the engine process writes to stderr (Ruby's fatal messages). */
    private static final String STDERR_FILE = ".engine-stderr";
    private static final long STDERR_MAX_BYTES = 1 << 20;
    private static final int STDERR_TAIL_CHARS = 8000;
    /**
     * The engine process writes here whether its game is on screen and
     * whether the player asked to leave it: "pid shown leaving". The next
     * start reads it to tell a game the system closed under the player's
     * eyes from one that was in the background or that the player left.
     */
    private static final String STATE_FILE = ".engine-state";
    /** What the preload writes to stderr when the game itself calls exit or exit!. */
    static final String CLOSED_ITSELF = "[Retrodex] the game closed itself";
    private static boolean sShown;
    private static boolean sLeaving;
    private static FileOutputStream stderrOut;

    private ErrorReports() {}

    public static File dir(Context ctx) {
        File d = new File(new File(ctx.getFilesDir(), "retrodex"), "reports");
        if (!d.isDirectory())
            d.mkdirs();
        return d;
    }

    /** Saves one report (adds id and occurred_at when missing). Never throws. */
    public static void save(Context ctx, JSONObject report) {
        try {
            File d = dir(ctx);
            if (!report.has("occurred_at"))
                report.put("occurred_at", iso(System.currentTimeMillis()));
            String id = System.currentTimeMillis() + "-" + UUID.randomUUID().toString().substring(0, 8);
            File part = new File(d, id + ".part");
            try (FileOutputStream os = new FileOutputStream(part)) {
                os.write(report.toString().getBytes(StandardCharsets.UTF_8));
            }
            if (!part.renameTo(new File(d, id + ".json")))
                part.delete();
            trim(d);
        } catch (Exception e) {
            Log.w(TAG, "cannot save report", e);
        }
    }

    /** Keeps only the newest MAX_FILES reports. */
    private static void trim(File d) {
        File[] files = d.listFiles((f, name) -> name.endsWith(".json"));
        if (files == null || files.length <= MAX_FILES)
            return;
        Arrays.sort(files, (a, b) -> a.getName().compareTo(b.getName()));
        for (int i = 0; i < files.length - MAX_FILES; i++)
            files[i].delete();
    }

    /** Remembers which game the engine process is running (read for crash reports). */
    public static void markGame(Context ctx, String gamePath) {
        try {
            File f = new File(dir(ctx), GAME_FILE);
            if (gamePath == null) {
                f.delete();
                return;
            }
            try (FileOutputStream os = new FileOutputStream(f)) {
                os.write(gamePath.getBytes(StandardCharsets.UTF_8));
            }
        } catch (Exception e) {
            Log.w(TAG, "cannot mark game", e);
        }
    }

    private static String lastGame(Context ctx) {
        try {
            File f = new File(dir(ctx), GAME_FILE);
            if (f.isFile())
                return new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8);
        } catch (Exception ignored) {
        }
        return null;
    }

    /**
     * Engine process: sends its stderr (fd 2, not shown in logcat on Android)
     * to a file, emptied at every start. Native code that stops the engine
     * with exit(1) (e.g. Ruby's "[FATAL] failed to allocate memory") prints
     * the reason there just before; collectExits adds it to the report. The
     * file is emptied again if it grows past 1 MB (chatty games).
     */
    public static void captureStderr(Context ctx) {
        if (stderrOut != null)
            return;
        try {
            File f = new File(dir(ctx), STDERR_FILE);
            stderrOut = new FileOutputStream(f, false);
            stderrOut.close();
            // Append mode: after a truncate the writes go on at the new end.
            stderrOut = new FileOutputStream(f, true);
            android.system.Os.dup2(stderrOut.getFD(), 2);
            final java.io.FileDescriptor fd = stderrOut.getFD();
            Thread t = new Thread(() -> {
                while (true) {
                    try {
                        Thread.sleep(5000);
                        if (android.system.Os.fstat(fd).st_size > STDERR_MAX_BYTES)
                            android.system.Os.ftruncate(fd, 0);
                    } catch (Exception e) {
                        return;
                    }
                }
            }, "retrodex-stderr");
            t.setDaemon(true);
            t.start();
        } catch (Exception e) {
            Log.w(TAG, "stderr not captured", e);
        }
    }

    /** Engine process: the game came on screen (true) or went away (false). */
    public static void shown(Context ctx, boolean shown) {
        sShown = shown;
        writeState(ctx);
    }

    /**
     * Engine process: the player left the game (back to the Library, a
     * restart) or the activity is ending. What ends the process from now
     * on is not a problem of the game.
     */
    public static void leaving(Context ctx) {
        sLeaving = true;
        writeState(ctx);
    }

    private static void writeState(Context ctx) {
        try (FileOutputStream os = new FileOutputStream(new File(dir(ctx), STATE_FILE))) {
            os.write((Process.myPid() + " " + (sShown ? 1 : 0) + " " + (sLeaving ? 1 : 0))
                    .getBytes(StandardCharsets.UTF_8));
        } catch (Exception e) {
            Log.w(TAG, "cannot write engine state", e);
        }
    }

    /** {shown, leaving} of the engine process with this pid, or null if it wrote nothing. */
    private static boolean[] stateOf(Context ctx, int pid) {
        try {
            File f = new File(dir(ctx), STATE_FILE);
            if (!f.isFile())
                return null;
            String[] p = new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8).trim().split(" ");
            if (p.length != 3 || Integer.parseInt(p[0]) != pid)
                return null;
            return new boolean[] { p[1].equals("1"), p[2].equals("1") };
        } catch (Exception e) {
            return null;
        }
    }

    /**
     * Engine process: the game's scripts ended without the player leaving.
     * Most of the time the player chose to quit in the game's own menu, and
     * the game ends with status 0 as on a computer: no report. A game that
     * calls exit itself while it is on screen (the preload writes it to
     * stderr) ends the same way, without a word: that one is reported.
     */
    public static void gameEnded(Context ctx, String gamePath) {
        try {
            if (!sShown || sLeaving)
                return;
            String tail = stderrTail(ctx);
            if (tail == null || !tail.contains(CLOSED_ITSELF))
                return;
            JSONObject r = new JSONObject();
            r.put("kind", "native");
            r.put("message", "The game closed itself while on screen (status 0)");
            r.put("game_path", gamePath);
            r.put("log_tail", tail + "\n" + logTail());
            JSONObject extra = new JSONObject();
            extra.put("process", Build.VERSION.SDK_INT >= 28 ? Application.getProcessName() : ctx.getPackageName() + ":engine");
            extra.put("reason", "GAME_CLOSED_ITSELF");
            extra.put("status", 0);
            android.os.Debug.MemoryInfo mem = new android.os.Debug.MemoryInfo();
            android.os.Debug.getMemoryInfo(mem);
            extra.put("pss_kb", mem.getTotalPss());
            extra.put("rss_kb", rssKb());
            r.put("extra", extra);
            save(ctx, r);
        } catch (Exception e) {
            Log.w(TAG, "cannot save game end", e);
        }
    }

    private static long rssKb() {
        try {
            String[] statm = new String(Files.readAllBytes(new File("/proc/self/statm").toPath()),
                    StandardCharsets.UTF_8).trim().split(" ");
            return Long.parseLong(statm[1]) * android.system.Os.sysconf(android.system.OsConstants._SC_PAGESIZE) / 1024;
        } catch (Exception e) {
            return -1;
        }
    }

    private static String stderrTail(Context ctx) {
        try {
            File f = new File(dir(ctx), STDERR_FILE);
            if (!f.isFile() || f.length() == 0)
                return null;
            String all = new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8);
            // Ruby warnings and GL shader notes fill the file in every game:
            // left out, so the tail keeps what came before the exit.
            // A Ruby crash ([BUG]) ends with the loaded files and the whole
            // memory map: 8 KB of map alone came in reports 95 and 98, and the
            // reason above it was cut. Those two lists are left out.
            StringBuilder sb = new StringBuilder();
            boolean list = false;
            for (String line : all.split("\n")) {
                if (line.contains("warning:") || line.contains("bLocation"))
                    continue;
                if (line.startsWith("* Process memory map") || line.startsWith("* Loaded features")) {
                    list = true;
                    sb.append(line).append(" (left out)\n");
                    continue;
                }
                if (list && (line.startsWith(" ") || line.matches("^[0-9a-f]+-[0-9a-f]+ .*") || line.trim().isEmpty()))
                    continue;
                list = false;
                if (line.matches("^[0-9a-f]{6,}-[0-9a-f]{6,} [-rwxps]{4} .*"))
                    continue;
                sb.append(line).append('\n');
            }
            String s = sb.toString();
            if (s.trim().isEmpty())
                return null;
            if (s.length() > STDERR_TAIL_CHARS)
                s = s.substring(s.length() - STDERR_TAIL_CHARS);
            return "(engine stderr, last run)\n" + s;
        } catch (Exception e) {
            return null;
        }
    }

    /** The last lines this process wrote to logcat (apps can read their own). */
    public static String logTail() {
        StringBuilder sb = new StringBuilder();
        java.lang.Process p = null;
        try {
            // The engine and app tags at any level; other tags (Android UI,
            // vendor services) only from warnings up, so the tail keeps what
            // matters for a game problem instead of system noise.
            p = new ProcessBuilder("logcat", "-d", "-t", "400", "-v", "time",
                    "--pid=" + Process.myPid(),
                    "mkxp:V", "SDL:V", "SDL/APP:V", "SDL/AUDIO:V", "openal:V",
                    "RetrodexReports:V", "mkxp-z[Activity]:V", "ReactNativeJS:V",
                    "AndroidRuntime:V", "libc:V", "DEBUG:V",
                    "libretrodroid:V", "Retrodex[Handheld]:V", "*:W")
                    .redirectErrorStream(true).start();
            try (BufferedReader r = new BufferedReader(
                    new InputStreamReader(p.getInputStream(), StandardCharsets.UTF_8))) {
                String line;
                while ((line = r.readLine()) != null) {
                    sb.append(line).append('\n');
                    if (sb.length() > MAX_LOG_CHARS * 2)
                        sb.delete(0, sb.length() - MAX_LOG_CHARS);
                }
            }
        } catch (Exception e) {
            sb.append("(logcat not available: ").append(e).append(")");
        } finally {
            if (p != null)
                p.destroy();
        }
        if (sb.length() > MAX_LOG_CHARS)
            sb.delete(0, sb.length() - MAX_LOG_CHARS);
        return sb.toString();
    }

    /**
     * The phone's graphics driver (GL_RENDERER, vendor and version), read
     * from a tiny offscreen OpenGL ES context of our own. The engine's own
     * log lines about it are long gone from logcat by the time a player
     * reports a problem. The display is never terminated: the game uses it.
     */
    private static String glInfo() {
        android.opengl.EGLDisplay dpy = null;
        android.opengl.EGLContext ctx = null;
        android.opengl.EGLSurface surf = null;
        try {
            dpy = android.opengl.EGL14.eglGetDisplay(android.opengl.EGL14.EGL_DEFAULT_DISPLAY);
            int[] ver = new int[2];
            if (!android.opengl.EGL14.eglInitialize(dpy, ver, 0, ver, 1))
                return null;
            int[] attrs = {
                android.opengl.EGL14.EGL_RENDERABLE_TYPE, android.opengl.EGL14.EGL_OPENGL_ES2_BIT,
                android.opengl.EGL14.EGL_SURFACE_TYPE, android.opengl.EGL14.EGL_PBUFFER_BIT,
                android.opengl.EGL14.EGL_NONE };
            android.opengl.EGLConfig[] configs = new android.opengl.EGLConfig[1];
            int[] count = new int[1];
            if (!android.opengl.EGL14.eglChooseConfig(dpy, attrs, 0, configs, 0, 1, count, 0) || count[0] == 0)
                return null;
            ctx = android.opengl.EGL14.eglCreateContext(dpy, configs[0], android.opengl.EGL14.EGL_NO_CONTEXT,
                    new int[] { android.opengl.EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, android.opengl.EGL14.EGL_NONE }, 0);
            surf = android.opengl.EGL14.eglCreatePbufferSurface(dpy, configs[0],
                    new int[] { android.opengl.EGL14.EGL_WIDTH, 1, android.opengl.EGL14.EGL_HEIGHT, 1, android.opengl.EGL14.EGL_NONE }, 0);
            if (ctx == null || ctx == android.opengl.EGL14.EGL_NO_CONTEXT || surf == null
                    || !android.opengl.EGL14.eglMakeCurrent(dpy, surf, surf, ctx))
                return null;
            int[] maxTex = new int[1];
            android.opengl.GLES20.glGetIntegerv(android.opengl.GLES20.GL_MAX_TEXTURE_SIZE, maxTex, 0);
            return "Renderer: " + android.opengl.GLES20.glGetString(android.opengl.GLES20.GL_RENDERER)
                    + "\nVendor: " + android.opengl.GLES20.glGetString(android.opengl.GLES20.GL_VENDOR)
                    + "\nVersion: " + android.opengl.GLES20.glGetString(android.opengl.GLES20.GL_VERSION)
                    + "\nMax texture size: " + maxTex[0];
        } catch (Throwable e) {
            return null;
        } finally {
            if (dpy != null) {
                android.opengl.EGL14.eglMakeCurrent(dpy, android.opengl.EGL14.EGL_NO_SURFACE,
                        android.opengl.EGL14.EGL_NO_SURFACE, android.opengl.EGL14.EGL_NO_CONTEXT);
                if (surf != null && surf != android.opengl.EGL14.EGL_NO_SURFACE)
                    android.opengl.EGL14.eglDestroySurface(dpy, surf);
                if (ctx != null && ctx != android.opengl.EGL14.EGL_NO_CONTEXT)
                    android.opengl.EGL14.eglDestroyContext(dpy, ctx);
            }
        }
    }

    /**
     * A problem the player reports from the in-game menu (something wrong
     * that is not a crash, e.g. a black map): engine log, graphics driver and
     * game, sent like the other reports.
     */
    public static void saveUserReport(Context ctx, String gamePath) {
        saveUserReport(ctx, gamePath, null);
    }

    /**
     * The same report with what only the caller knows: for a GBA/DS game the
     * console, ROM name and size, screen layout and orientation. Never the
     * ROM or the saves.
     */
    public static void saveUserReport(Context ctx, String gamePath, JSONObject more) {
        try {
            JSONObject r = new JSONObject();
            r.put("kind", "user_report");
            r.put("message", "Problem reported by the player");
            r.put("game_path", gamePath);
            r.put("log_tail", logTail());
            JSONObject extra = more != null ? more : new JSONObject();
            String gl = glInfo();
            if (gl != null)
                extra.put("gl", gl);
            extra.put("hardware", Build.HARDWARE);
            extra.put("soc", Build.VERSION.SDK_INT >= 31 ? Build.SOC_MANUFACTURER + " " + Build.SOC_MODEL : Build.BOARD);
            r.put("extra", extra);
            save(ctx, r);
        } catch (Exception e) {
            Log.w(TAG, "cannot save user report", e);
        }
    }

    /** An error dialog of the engine (mkxp-z shows Ruby exceptions this way). */
    public static void saveEngineMessage(Context ctx, String gamePath, int flags, String title, String message) {
        try {
            JSONObject r = new JSONObject();
            // SDL_MESSAGEBOX_ERROR = 0x10; other dialogs come from the game's own print.
            r.put("kind", (flags & 0x10) != 0 ? "ruby" : "engine_message");
            r.put("message", (title != null && !title.isEmpty() ? title + "\n" : "") + message);
            r.put("game_path", gamePath);
            r.put("log_tail", logTail());
            save(ctx, r);
        } catch (Exception e) {
            Log.w(TAG, "cannot save engine message", e);
        }
    }

    /**
     * Turns abnormal exits of any Retrodex process (app or engine) since the
     * last call into reports. Android 11+ only.
     */
    public static void collectExits(Context ctx) {
        if (Build.VERSION.SDK_INT < 30)
            return;
        try {
            SharedPreferences prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
            long last = prefs.getLong(PREF_LAST_EXIT, -1);
            ActivityManager am = (ActivityManager) ctx.getSystemService(Context.ACTIVITY_SERVICE);
            List<ApplicationExitInfo> exits = am.getHistoricalProcessExitReasons(null, 0, 16);
            long newest = last;
            for (ApplicationExitInfo e : exits) {
                newest = Math.max(newest, e.getTimestamp());
                // First run: only remember where we are, report nothing old.
                if (last < 0 || e.getTimestamp() <= last)
                    continue;
                boolean byTheSystem = closedOnScreen(ctx, e);
                if (!byTheSystem && !isAbnormal(e))
                    continue;
                JSONObject r = new JSONObject();
                r.put("kind", "native");
                r.put("occurred_at", iso(e.getTimestamp()));
                r.put("message", (byTheSystem ? "Android closed the game while on screen: " : "")
                        + reasonName(e.getReason()) + " in " + e.getProcessName()
                        + " (status " + e.getStatus() + ")"
                        + (e.getDescription() != null ? ": " + e.getDescription() : ""));
                if (e.getProcessName() != null && e.getProcessName().endsWith(":engine")) {
                    r.put("game_path", lastGame(ctx));
                    r.put("log_tail", stderrTail(ctx));
                }
                JSONObject extra = new JSONObject();
                extra.put("process", e.getProcessName());
                extra.put("reason", reasonName(e.getReason()));
                extra.put("status", e.getStatus());
                extra.put("pss_kb", e.getPss());
                extra.put("rss_kb", e.getRss());
                extra.put("importance", e.getImportance());
                r.put("extra", extra);
                if (e.getReason() == ApplicationExitInfo.REASON_ANR)
                    r.put("backtrace", readTrace(e));
                save(ctx, r);
            }
            prefs.edit().putLong(PREF_LAST_EXIT, Math.max(newest, 0)).apply();
        } catch (Exception e) {
            Log.w(TAG, "cannot read exit reasons", e);
        }
    }

    /**
     * The system ended the engine while its game was on screen and the
     * player had not left it: low memory, or a SIGKILL from Android. Not
     * the player closing the app (USER_REQUESTED, or the swipe in the recent
     * apps, after which the game is no longer on screen), not a game in the
     * background, not our own kill when the engine is slow to stop.
     */
    static boolean closedOnScreen(Context ctx, ApplicationExitInfo e) {
        if (e.getProcessName() == null || !e.getProcessName().endsWith(":engine"))
            return false;
        int reason = e.getReason();
        boolean system = reason == ApplicationExitInfo.REASON_LOW_MEMORY
                || reason == ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE
                || (reason == ApplicationExitInfo.REASON_SIGNALED && e.getStatus() == 9)
                || (reason == ApplicationExitInfo.REASON_OTHER && e.getDescription() != null
                        && !e.getDescription().contains("remove task"));
        if (!system)
            return false;
        if (e.getImportance() > ActivityManager.RunningAppProcessInfo.IMPORTANCE_VISIBLE)
            return false;
        boolean[] state = stateOf(ctx, e.getPid());
        return state != null && state[0] && !state[1];
    }

    private static boolean isAbnormal(ApplicationExitInfo e) {
        switch (e.getReason()) {
            case ApplicationExitInfo.REASON_CRASH:
            case ApplicationExitInfo.REASON_CRASH_NATIVE:
            case ApplicationExitInfo.REASON_ANR:
            case ApplicationExitInfo.REASON_INITIALIZATION_FAILURE:
                return true;
            case ApplicationExitInfo.REASON_EXIT_SELF:
                // The engine closing itself with an error code (a normal
                // exit, e.g. back to the Library, is status 0).
                return e.getStatus() != 0 && e.getProcessName() != null
                        && e.getProcessName().endsWith(":engine");
            case ApplicationExitInfo.REASON_SIGNALED:
                // SIGKILL (9) is how Android ends processes it no longer needs.
                return e.getStatus() != 9;
            default:
                return false;
        }
    }

    private static String readTrace(ApplicationExitInfo e) {
        try (InputStream in = e.getTraceInputStream()) {
            if (in == null)
                return null;
            byte[] buf = new byte[20000];
            int n = 0, k;
            while (n < buf.length && (k = in.read(buf, n, buf.length - n)) > 0)
                n += k;
            return new String(buf, 0, n, StandardCharsets.UTF_8);
        } catch (Exception ex) {
            return null;
        }
    }

    private static String reasonName(int reason) {
        switch (reason) {
            case ApplicationExitInfo.REASON_CRASH: return "CRASH";
            case ApplicationExitInfo.REASON_CRASH_NATIVE: return "CRASH_NATIVE";
            case ApplicationExitInfo.REASON_ANR: return "ANR";
            case ApplicationExitInfo.REASON_SIGNALED: return "SIGNALED";
            case ApplicationExitInfo.REASON_INITIALIZATION_FAILURE: return "INITIALIZATION_FAILURE";
            case ApplicationExitInfo.REASON_EXIT_SELF: return "EXIT_SELF";
            case ApplicationExitInfo.REASON_LOW_MEMORY: return "LOW_MEMORY";
            case ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE: return "EXCESSIVE_RESOURCE_USAGE";
            case ApplicationExitInfo.REASON_OTHER: return "OTHER";
            default: return "REASON_" + reason;
        }
    }

    private static String iso(long ms) {
        java.text.SimpleDateFormat f = new java.text.SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSSXXX", java.util.Locale.ROOT);
        return f.format(new java.util.Date(ms));
    }
}
