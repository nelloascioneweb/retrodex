package com.mkxpz;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.app.ActivityManager;
import android.app.AlertDialog;
import android.app.Dialog;
import android.content.Context;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.text.SpannableStringBuilder;
import android.text.Spanned;
import android.text.style.ForegroundColorSpan;
import android.util.Log;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.webkit.JavascriptInterface;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.RelativeLayout;
import android.widget.TextView;

import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.util.HashMap;
import java.util.Map;

/**
 * Italian subtitles over a game in English. The preload (RetrodexSubs in
 * win32_wrap.rb) says which dialogue is on the screen, the translator in a
 * hidden WebView (assets/subs: Bergamot, the one of Firefox) turns it into
 * Italian on the phone, and this class writes it over the picture. The game is
 * never changed.
 */
public final class Subtitles
{
    private static final String TAG = "RetrodexSubs";
    private static final String HOME = "https://subs.retrodex.invalid/";
    /** What the translator takes, in MB, with some to spare. */
    private static final int NEEDED = 600;
    public interface Engine
    {
        String variable(String name);
        /** {left, top, width, height} of the picture, when it is not the whole view with the shape of RETRODEX_SIZE. */
        default double[] picture() { return null; }
        default void place(double left, double top, double width, double height) { }
    }

    private final Activity mActivity;
    private final ViewGroup mRoot;
    private final View mPicture;
    private final Engine mEngine;
    private final SubtitlesMenu.Look mLooks;
    // On or off for this game alone ("italian": nothing to translate); the look is for all.
    private final File mSwitch;
    private final boolean mItalian;
    /** What the game speaks and what the player reads: "es", "it". Without a word from the Library, English to Italian. */
    private final String mFrom, mTo;
    private final Handler mMain = new Handler(Looper.getMainLooper());
    private final TextView mText;
    private final GradientDrawable mGround = new GradientDrawable();
    private boolean mOn;
    private WebView mWeb;
    private boolean mReady, mNamed, mGone, mTold;
    private int mDeaths = 0, mTurns = 0;
    private String mLast, mFailure, mNames;
    private int mId = 0;
    // Where the game's own box is, in thousandths of the picture's height.
    private int mBoxTop = -1, mBoxBottom = -1;
    private boolean mAsks, mFight;

    public Subtitles(Activity activity, ViewGroup root, View picture, Engine engine, String gamePath)
    {
        mActivity = activity;
        mRoot = root;
        mPicture = picture;
        mEngine = engine;
        // The same name as in src/lib/subtitles.ts.
        String path = String.valueOf(gamePath).replaceAll("/+$", "");
        path = path.substring(path.lastIndexOf("/files/") < 0 ? 0 : path.lastIndexOf("/files/") + 7);
        mSwitch = new File(activity.getFilesDir(), "subtitles/" + path.replaceAll("[^A-Za-z0-9]", "_"));
        String now = read();
        mItalian = now.equals("italian");
        String[] pair = read(new File(mSwitch.getPath() + ".lang")).split(" ");
        boolean told = pair.length == 2 && pair[0].matches("en|es|fr|it") && pair[1].matches("en|es|fr|it") && !pair[0].equals(pair[1]);
        mFrom = told ? pair[0] : "en";
        mTo = told ? pair[1] : "it";
        mOn = now.equals("on");
        mLooks = new SubtitlesMenu.Look(activity);

        mText = new TextView(activity);
        mText.setTextColor(Color.WHITE);
        mText.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        mText.setGravity(Gravity.CENTER);
        mText.setShadowLayer(3f, 0f, 1f, 0xCC000000);
        mText.setVisibility(View.INVISIBLE);
        mText.setBackground(mGround);
        // Right over the picture: the on-screen buttons and the menu stay above it.
        root.addView(mText, root.indexOfChild(picture) + 1, new ViewGroup.LayoutParams(
            ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        mText.addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> place());
        picture.addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> v.post(this::dress));
        if (on())
            startTranslator();
        mMain.post(mLook);
    }

    public boolean on() { return mOn; }

    /** Is there free memory for so many MB more, before Android starts closing programs? */
    private boolean room(int mb)
    {
        ActivityManager.MemoryInfo m = new ActivityManager.MemoryInfo();
        ((ActivityManager) mActivity.getSystemService(Context.ACTIVITY_SERVICE)).getMemoryInfo(m);
        return !m.lowMemory && m.availMem - m.threshold > (long) mb << 20;
    }

    private String read() { return read(mSwitch); }

    private static String read(File file)
    {
        try (FileInputStream in = new FileInputStream(file)) {
            byte[] b = new byte[16];
            int n = in.read(b);
            return n <= 0 ? "" : new String(b, 0, n, "UTF-8").trim();
        } catch (IOException e) {
            return "";
        }
    }

    private void write(boolean on)
    {
        mSwitch.getParentFile().mkdirs();
        try (FileOutputStream out = new FileOutputStream(mSwitch)) {
            out.write((on ? "on" : "off").getBytes("UTF-8"));
        } catch (IOException e) {
            Log.w(TAG, "Not kept", e);
        }
    }

    // ------------------------------------------------- what the game says

    private final Runnable mLook = new Runnable() {
        @Override public void run()
        {
            if (mGone || mActivity.isFinishing())
                return;
            if (on())
                look();
            // The game comes first: with the memory almost over, the translator goes.
            if (mWeb != null && ++mTurns % 100 == 0 && !room(0)) {
                Log.w(TAG, "Little memory: stopped");
                stopTranslator();
                mFailure = say("room");
                mLast = null;
            }
            mMain.postDelayed(this, 50);
        }
    };

    private void look()
    {
        if (!mNamed && mReady) {
            String names = mEngine.variable("RETRODEX_SUBS_NAMES");
            if (names != null && !names.isEmpty() && names.equals(mNames)) {
                mNamed = true;
                mWeb.evaluateJavascript("names('" + safe(names) + "')", null);
            }
            mNames = names;
        }
        String said = mEngine.variable("RETRODEX_SUBS");
        if (said == null || said.isEmpty()) {
            if (mLast != null) {
                mLast = null;
                mId++;
                mText.setVisibility(View.INVISIBLE);
            }
            return;
        }
        if (said.equals(mLast))
            return;
        int a = said.indexOf('|'), b = said.lastIndexOf('|');
        // Read while the game was writing it: again in a moment.
        if (a <= 0 || b <= a || !said.substring(0, a).equals(said.substring(b + 1)))
            return;
        mLast = said;
        mId++;
        String parts = said.substring(a + 1, b);
        try {
            String[] p = new String(android.util.Base64.decode(parts, android.util.Base64.DEFAULT), "UTF-8").split("\u001f", -1);
            mBoxTop = Integer.parseInt(p[3]);
            mBoxBottom = Integer.parseInt(p[4]);
            mAsks = p.length > 7;
            mFight = "1".equals(mEngine.variable("RETRODEX_SUBS_FIGHT"));
            // Before the translation: a list that opens must not stay under the old words.
            if (mAsks && mText.getVisibility() == View.VISIBLE)
                dress();
        } catch (Exception e) {
            Log.w(TAG, "Not understood: " + e);
            return;
        }
        if (mFailure != null) {
            // Said over one dialogue, not over all of them.
            if (!mTold)
                write(mFailure);
            else
                mText.setVisibility(View.INVISIBLE);
            mTold = true;
        }
        else if (!mReady)
            write(say("wait"));
        if (mWeb != null)
            mWeb.evaluateJavascript("say(" + mId + ",'" + safe(parts) + "')", null);
    }

    private static String safe(String base64) { return base64.replaceAll("[^A-Za-z0-9+/=]", ""); }

    // ------------------------------------------------- the translator

    @SuppressLint({ "SetJavaScriptEnabled", "JavascriptInterface" })
    private void startTranslator()
    {
        if (mWeb != null || mDeaths > 2)
            return;
        // Through English there are two models.
        if (!room(mFrom.equals("en") || mTo.equals("en") ? NEEDED : NEEDED + 250)) {
            mFailure = say("room");
            return;
        }
        try {
            // The app's own process may have a WebView too: each has its folder.
            if (Build.VERSION.SDK_INT >= 28 && mDeaths == 0)
                try { WebView.setDataDirectorySuffix(mEngine instanceof GbaWords || mEngine instanceof DsWords ? "subtitles-gba" : "subtitles"); } catch (IllegalStateException e) { Log.w(TAG, "suffix", e); }
            mWeb = new WebView(mActivity);
        } catch (RuntimeException e) {
            mFailure = say("web");
            Log.w(TAG, "No WebView", e);
            return;
        }
        mWeb.getSettings().setJavaScriptEnabled(true);
        mWeb.getSettings().setAllowFileAccess(false);
        mWeb.getSettings().setAllowContentAccess(false);
        if (Build.VERSION.SDK_INT >= 26)
            mWeb.setRendererPriorityPolicy(WebView.RENDERER_PRIORITY_IMPORTANT, false);
        mWeb.addJavascriptInterface(new Answers(), "Android");
        mWeb.setWebViewClient(new WebViewClient() {
            // Only the files inside the app: nothing is asked to the network.
            @Override public WebResourceResponse shouldInterceptRequest(WebView v, WebResourceRequest request)
            {
                String url = request.getUrl().toString();
                String name = url.startsWith(HOME) ? url.substring(HOME.length()).replaceAll("\\?.*", "") : "";
                Map<String, String> headers = new HashMap<>();
                if (name.matches("[a-z-]+\\.[a-z]+")) {
                    String type = name.endsWith(".html") ? "text/html" : name.endsWith(".js") ? "text/javascript"
                        : name.endsWith(".wasm") ? "application/wasm" : "application/octet-stream";
                    try {
                        return new WebResourceResponse(type, "utf-8", 200, "OK", headers, name.endsWith(".gz")
                            ? new FileInputStream(new File(mActivity.getFilesDir(), "subtitles/models/" + name.replace(".gz", "-1.bin.gz")))
                            : mActivity.getAssets().open("subs/" + name));
                    } catch (IOException e) {
                        Log.w(TAG, "No " + name);
                    }
                }
                return new WebResourceResponse("text/plain", "utf-8", 404, "Not found", headers, new ByteArrayInputStream(new byte[0]));
            }

            // Android may end the translator to save memory: never the game with it.
            @Override public boolean onRenderProcessGone(WebView v, RenderProcessGoneDetail detail)
            {
                Log.w(TAG, "The translator was closed");
                mDeaths++;
                stopTranslator();
                if (mDeaths > 2)
                    mFailure = say("room");
                else
                    mMain.postDelayed(() -> { mLast = null; if (on() && !mGone) startTranslator(); }, 2000);
                return true;
            }
        });
        mWeb.loadUrl(HOME + "index.html?from=" + mFrom + "&to=" + mTo);
    }

    private void stopTranslator()
    {
        mReady = mNamed = false;
        mNames = null;
        if (mWeb != null)
            mWeb.destroy();
        mWeb = null;
    }

    private final class Answers
    {
        @JavascriptInterface public void ready(int ms)
        {
            Log.i(TAG, "ready in " + ms + " ms");
            mMain.post(() -> mReady = true);
        }

        @JavascriptInterface public void show(int id, String text, String choices, int chosen, int ms)
        {
            Log.i(TAG, "translated in " + ms + " ms");
            mMain.post(() -> {
                if (id != mId || !on() || mGone)
                    return;
                if (text.isEmpty() && choices.isEmpty()) {
                    mText.setVisibility(View.INVISIBLE);
                    return;
                }
                SpannableStringBuilder all = new SpannableStringBuilder(text);
                if (!choices.isEmpty()) {
                    if (!text.isEmpty())
                        all.append("\n");
                    String[] list = choices.split("\u001f", -1);
                    for (int i = 0; i < list.length; i++) {
                        if (i > 0)
                            all.append(text.isEmpty() ? "\n" : "   ");
                        int from = all.length();
                        all.append(i == chosen ? "▸\u00a0" : "").append(list[i].replace(' ', '\u00a0'));
                        if (i == chosen)
                            all.setSpan(new ForegroundColorSpan(0xFFFFD23E), from, all.length(), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
                    }
                }
                write(all);
            });
        }

        @JavascriptInterface public void failed(String why)
        {
            Log.w(TAG, "failed: " + why);
            mMain.post(() -> {
                if (!mReady)
                    mFailure = why.equals("missing") ? say("missing") : say("failed") + why;
            });
        }
    }

    // ------------------------------------------------- over the picture

    private void write(CharSequence text)
    {
        mText.setText(text);
        dress();
        mText.setVisibility(View.VISIBLE);
    }

    /** {left, top, width, height} of what the game draws: centred, with its own shape. */
    private double[] picture()
    {
        double[] own = mEngine.picture();
        if (own != null)
            return own;
        double w = mPicture.getWidth(), h = mPicture.getHeight(), shape = 0.75;
        String size = mEngine.variable("RETRODEX_SIZE");
        try {
            int x = size == null ? -1 : size.indexOf('x');
            if (x > 0)
                shape = Double.parseDouble(size.substring(x + 1)) / Double.parseDouble(size.substring(0, x));
        } catch (NumberFormatException e) {
            // the usual shape
        }
        double pw = Math.min(w, h / shape), ph = pw * shape;
        return new double[] { mPicture.getLeft() + (w - pw) / 2, mPicture.getTop() + (h - ph) / 2, pw, ph };
    }

    private void dress()
    {
        double[] p = picture();
        if (p[2] <= 0)
            return;
        float px = (float) (p[3] * mLooks.size());
        mText.setTextSize(TypedValue.COMPLEX_UNIT_PX, px);
        mText.setTextColor(mLooks.colour());
        mGround.setColor(mLooks.ground());
        mGround.setCornerRadius(px * 0.4f);
        mText.setPadding((int) (px * 0.7), (int) (px * 0.25), (int) (px * 0.7), (int) (px * 0.3));
        mText.setMaxWidth((int) (p[2] * (beside() ? 0.52 : 0.97)));
        place();
    }

    private int top() { return mBoxTop < 0 ? 720 : mBoxTop; }
    private int bottom() { return mBoxTop < 0 ? 1000 : mBoxBottom; }

    /** In a battle the health of ours is over the box at the right, the foe's high at the left: the strip keeps to the free side. */
    private boolean beside() { return mFight && top() > 250; }

    private void place()
    {
        double[] p = picture();
        double gap = p[3] * 0.012, h = mText.getHeight();
        double y;
        int place = mLooks.place();
        // Where the player dragged it, never over the game's own box.
        if (place == SubtitlesMenu.Look.FREE && top() > 250 && (!mAsks || mFight))
            y = p[1] + gap + Math.max(0, p[3] * top() / 1000 - 2 * gap - h) * mLooks.height();
        // The list of answers stands over the box: not on top of it.
        else if ((place == SubtitlesMenu.Look.TOP || mAsks && !mFight) && top() > 250)
            y = p[1] + gap;
        else if (top() > 250)
            y = p[1] + p[3] * top() / 1000 - gap - h;
        // A box at the top, its list under it: at the foot of the picture.
        else if (mAsks)
            y = p[1] + p[3] - gap - h;
        else
            y = p[1] + p[3] * bottom() / 1000 + gap;
        y = Math.max(p[1], Math.min(y, p[1] + p[3] - h));
        double free = p[2] - mText.getWidth();
        mText.setX((float) (p[0] + (!beside() ? free / 2 : place == SubtitlesMenu.Look.TOP ? free - p[2] * 0.015 : p[2] * 0.015)));
        mText.setY((float) y);
    }

    // ------------------------------------------------- the menu

    void settings() { dialog().show(); }

    public Dialog dialog()
    {
        if (mItalian) {
            return new AlertDialog.Builder(mActivity, android.R.style.Theme_Material_Dialog_Alert)
                .setTitle(SubtitlesMenu.word(mTo, "title"))
                .setMessage(say("here"))
                .setPositiveButton(android.R.string.ok, null)
                .create();
        }
        return new SubtitlesMenu(mActivity, mLooks, mFrom, mTo, mOn, (on) -> {
            if (on != mOn) {
                mOn = on;
                write(on);
                mLast = null;
                mId++;
                mText.setVisibility(View.INVISIBLE);
                mFailure = null;
                mTold = false;
                mDeaths = 0;
                if (on)
                    startTranslator();
                else
                    stopTranslator();
            }
            dress();
        }).dialog();
    }

    private static final String[] TOLD = { "here", "room", "wait", "web", "failed", "missing" };
    private static final Map<String, String[]> TELL = new HashMap<>();
    static {
        TELL.put("it", new String[] { "Questo gioco è già nella tua lingua, o esiste una patch in italiano, molto migliore di una traduzione automatica.", "Sottotitoli fermi: poca memoria libera. Chiudi le altre app e riprova.", "Preparo i sottotitoli…", "Sottotitoli: su questo telefono manca Android System WebView.", "Sottotitoli non partiti: ", "Sottotitoli: la lingua non è ancora scaricata. Torna alla Libreria con internet attivo, poi riapri il gioco." });
        TELL.put("en", new String[] { "This game is already in your language.", "Subtitles stopped: little free memory. Close the other apps and try again.", "Getting the subtitles ready…", "Subtitles: this phone has no Android System WebView.", "The subtitles did not start: ", "Subtitles: the language is not downloaded yet. Go back to the Library with the internet on, then open the game again." });
        TELL.put("es", new String[] { "Este juego ya está en tu idioma.", "Subtítulos detenidos: poca memoria libre. Cierra las demás aplicaciones e inténtalo de nuevo.", "Preparando los subtítulos…", "Subtítulos: a este teléfono le falta Android System WebView.", "Los subtítulos no se han iniciado: ", "Subtítulos: el idioma aún no está descargado. Vuelve a la Biblioteca con internet activado y abre de nuevo el juego." });
        TELL.put("fr", new String[] { "Ce jeu est déjà dans votre langue.", "Sous-titres arrêtés : peu de mémoire libre. Fermez les autres applications et réessayez.", "Préparation des sous-titres…", "Sous-titres : Android System WebView manque sur ce téléphone.", "Les sous-titres n'ont pas démarré : ", "Sous-titres : la langue n'est pas encore téléchargée. Revenez à la Bibliothèque avec internet activé, puis rouvrez le jeu." });
    }
    private String say(String key) { return TELL.get(mTo)[java.util.Arrays.asList(TOLD).indexOf(key)]; }

    /** The picture has a new place: the phone was turned, or its buttons moved. */
    public void moved() { dress(); }

    public void close()
    {
        mGone = true;
        stopTranslator();
    }
}
