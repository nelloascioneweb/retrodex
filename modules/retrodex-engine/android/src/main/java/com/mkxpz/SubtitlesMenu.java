package com.mkxpz;

import android.app.Activity;
import android.app.Dialog;
import android.content.res.ColorStateList;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.GradientDrawable;
import android.text.Layout;
import android.text.StaticLayout;
import android.text.TextPaint;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.view.WindowInsets;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Switch;
import android.widget.TextView;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * How the subtitles look, with a small game above the choices that shows each
 * of them at once. The same look in every game.
 */
public final class SubtitlesMenu
{
    /** Kept in files/subtitles/look: "place size ground colour height", for every game. */
    public static final class Look
    {
        public static final int OVER = 0, TOP = 1, FREE = 2;
        static final double[] SIZES = { 0.043, 0.053, 0.066 };
        static final int[] GROUNDS = { 0x00, 0x73, 0xAD, 0xE6 };
        static final int[] COLOURS = { 0xFFFFFFFF, 0xFFFFE04A, 0xFF8FE3FF };
        private static final int[] FIRST = { OVER, 1, 2, 0, 450 }, LAST = { 2, 2, 3, 2, 1000 };
        final int[] set = FIRST.clone();
        private final File mFile;

        Look(Activity activity)
        {
            mFile = new File(activity.getFilesDir(), "subtitles/look");
            try (FileInputStream in = new FileInputStream(mFile)) {
                byte[] b = new byte[64];
                int n = in.read(b);
                String[] p = n <= 0 ? new String[0] : new String(b, 0, n, "UTF-8").trim().split(" ");
                for (int i = 0; i < Math.min(p.length, set.length); i++)
                    set[i] = Math.max(0, Math.min(LAST[i], Integer.parseInt(p[i])));
            } catch (IOException | NumberFormatException e) {
                // as at first
            }
        }

        int place() { return set[0]; }
        double size() { return SIZES[set[1]]; }
        int ground() { return GROUNDS[set[2]] << 24; }
        int colour() { return COLOURS[set[3]]; }
        /** From the top (0) to right over the box (1). */
        double height() { return set[4] / 1000.0; }
        void again() { System.arraycopy(FIRST, 0, set, 0, set.length); }

        void keep()
        {
            StringBuilder out = new StringBuilder();
            for (int v : set)
                out.append(out.length() > 0 ? " " : "").append(v);
            mFile.getParentFile().mkdirs();
            try (FileOutputStream f = new FileOutputStream(mFile)) {
                f.write(out.toString().getBytes("UTF-8"));
            } catch (IOException e) {
                android.util.Log.w("RetrodexSubs", "Look not kept", e);
            }
        }
    }

    public interface Changed { void now(boolean on); }

    // ------------------------------------------------- the words

    private static final String[] KEYS = { "title", "place", "over", "top", "free", "size", "colour", "ground", "all", "again", "tap", "drag", "close",
        "small", "medium", "large", "white", "yellow", "blue", "none", "light", "half", "dark" };
    private static final Map<String, String[]> WORDS = new HashMap<>();
    static {
        WORDS.put("it", new String[] { "Sottotitoli", "Posizione", "Sopra", "In alto", "Libera", "Grandezza", "Colore", "Sfondo", "L’aspetto vale per tutti i giochi", "Ripristina", "Tocca: altra frase", "Trascina il sottotitolo", "Chiudi",
            "Piccola", "Media", "Grande", "Bianco", "Giallo", "Celeste", "Nessuno", "Leggero", "Medio", "Scuro" });
        WORDS.put("en", new String[] { "Subtitles", "Position", "Over", "Top", "Free", "Size", "Colour", "Background", "The same look in every game", "Reset", "Tap: next line", "Drag the subtitle", "Close",
            "Small", "Medium", "Large", "White", "Yellow", "Light blue", "None", "Light", "Medium", "Dark" });
        WORDS.put("es", new String[] { "Subtítulos", "Posición", "Encima", "Arriba", "Libre", "Tamaño", "Color", "Fondo", "El aspecto vale para todos los juegos", "Restablecer", "Toca: otra frase", "Arrastra el subtítulo", "Cerrar",
            "Pequeño", "Mediano", "Grande", "Blanco", "Amarillo", "Celeste", "Ninguno", "Claro", "Medio", "Oscuro" });
        WORDS.put("fr", new String[] { "Sous-titres", "Position", "Au-dessus", "En haut", "Libre", "Taille", "Couleur", "Fond", "Le même aspect dans tous les jeux", "Réinitialiser", "Touchez : autre phrase", "Faites glisser le sous-titre", "Fermer",
            "Petite", "Moyenne", "Grande", "Blanc", "Jaune", "Bleu clair", "Aucun", "Léger", "Moyen", "Sombre" });
    }
    private static final Map<String, String[]> LINES = new HashMap<>();
    static {
        LINES.put("en", new String[] { "Hey, wait up! The tall grass is full of wild creatures!", "It's getting dark, and the bridge is still broken.", "Take my lantern. Bring it back when you're done." });
        LINES.put("it", new String[] { "Ehi, aspetta! L'erba alta è piena di creature selvagge!", "Si sta facendo buio, e il ponte è ancora rotto.", "Prendi la mia lanterna. Riportala quando hai finito." });
        LINES.put("es", new String[] { "¡Eh, espera! ¡La hierba alta está llena de criaturas salvajes!", "Está oscureciendo, y el puente sigue roto.", "Toma mi linterna. Devuélvemela cuando termines." });
        LINES.put("fr", new String[] { "Hé, attends ! Les hautes herbes sont pleines de créatures sauvages !", "Il commence à faire nuit, et le pont est encore cassé.", "Prends ma lanterne. Rapporte-la quand tu auras fini." });
    }

    static String word(String language, String key)
    {
        String[] w = WORDS.get(language);
        return (w == null ? WORDS.get("en") : w)[java.util.Arrays.asList(KEYS).indexOf(key)];
    }

    // ------------------------------------------------- the page

    private static final int BACK = 0xFF0F0A24, CARD = 0xFF1B1340, CHOSEN = 0xFF261B57, LINE = 0xFF33266E, CORAL = 0xFF7A62F0, YELLOW = 0xFF7CFFC4, SOFT = 0xFFB9B0E0;

    private final Activity mActivity;
    private final Look mLook;
    private final String mFrom, mTo;
    private final Changed mChanged;
    private final List<Runnable> mDraws = new ArrayList<>();
    private boolean mOn;
    /** From the settings of the app: no game, so nothing to switch on. */
    private boolean mLookOnly;
    private final float mDp;

    SubtitlesMenu(Activity activity, Look look, String from, String to, boolean on, Changed changed)
    {
        mActivity = activity;
        mLook = look;
        mFrom = from;
        mTo = to;
        mOn = on;
        mChanged = changed;
        mDp = activity.getResources().getDisplayMetrics().density;
    }

    /** From the Library, without a game behind; told once, when it closes. */
    public static void open(Activity activity, String from, String to, boolean on, boolean lookOnly, Changed closed)
    {
        boolean[] now = { on };
        SubtitlesMenu menu = new SubtitlesMenu(activity, new Look(activity), from, to, on || lookOnly, (is) -> now[0] = is);
        menu.mLookOnly = lookOnly;
        Dialog d = menu.dialog();
        d.setOnDismissListener(x -> closed.now(now[0]));
        d.show();
    }

    private int dp(double n) { return (int) Math.round(n * mDp); }
    private String say(String key) { return word(mTo, key); }

    private void draw()
    {
        for (Runnable r : mDraws)
            r.run();
    }

    private void changed()
    {
        mLook.keep();
        draw();
        mChanged.now(mOn);
    }

    Dialog dialog()
    {
        Dialog dialog = new Dialog(mActivity, android.R.style.Theme_Material_NoActionBar);
        dialog.requestWindowFeature(Window.FEATURE_NO_TITLE);
        LinearLayout page = new LinearLayout(mActivity);
        page.setBackgroundColor(BACK);
        ScrollView scroll = new ScrollView(mActivity);
        scroll.setBackgroundColor(BACK);
        scroll.setFillViewport(true);
        scroll.addView(page);
        // The camera's hole and the bars of the phone.
        scroll.setOnApplyWindowInsetsListener((v, in) -> {
            int l = in.getSystemWindowInsetLeft(), t = in.getSystemWindowInsetTop(), r = in.getSystemWindowInsetRight(), b = in.getSystemWindowInsetBottom();
            if (android.os.Build.VERSION.SDK_INT >= 28 && in.getDisplayCutout() != null) {
                l = Math.max(l, in.getDisplayCutout().getSafeInsetLeft());
                t = Math.max(t, in.getDisplayCutout().getSafeInsetTop());
                r = Math.max(r, in.getDisplayCutout().getSafeInsetRight());
            }
            v.setPadding(l, t, r, b);
            return in;
        });
        // Turned while it is open: the page is made again in the other shape.
        boolean[] wide = { !wide() };
        Runnable fill = () -> {
            if (wide[0] == wide())
                return;
            wide[0] = wide();
            page.removeAllViews();
            mDraws.clear();
            fill(page, wide[0], dialog);
            draw();
        };
        fill.run();
        scroll.addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> v.post(fill));
        dialog.setContentView(scroll);
        Window w = dialog.getWindow();
        if (w != null) {
            w.setBackgroundDrawable(new ColorDrawable(BACK));
            w.setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT);
        }
        return dialog;
    }

    private boolean wide()
    {
        android.content.res.Configuration c = mActivity.getResources().getConfiguration();
        return c.screenWidthDp > c.screenHeightDp;
    }

    private void fill(LinearLayout page, boolean wide, Dialog dialog)
    {
        page.setOrientation(LinearLayout.VERTICAL);
        page.setPadding(dp(16), dp(6), dp(16), dp(10));
        LinearLayout head = new LinearLayout(mActivity);
        head.setGravity(Gravity.CENTER_VERTICAL);
        TextView close = text("‹", 30, Color.WHITE);
        close.setContentDescription(say("close"));
        close.setGravity(Gravity.CENTER);
        close.setOnClickListener(v -> dialog.dismiss());
        head.addView(close, new LinearLayout.LayoutParams(dp(40), dp(48)));
        TextView title = text(say("title"), 21, Color.WHITE);
        title.setTypeface(Typeface.create("sans-serif-black", Typeface.NORMAL));
        head.addView(title, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1));
        Switch on = new Switch(mActivity);
        on.setContentDescription(say("title"));
        on.setMinHeight(dp(48));
        on.setChecked(mOn);
        int[][] states = { { android.R.attr.state_checked }, {} };
        on.setTrackTintList(new ColorStateList(states, new int[] { CORAL, LINE }));
        on.setThumbTintList(new ColorStateList(states, new int[] { Color.WHITE, SOFT }));
        on.setScaleX(1.25f);
        on.setScaleY(1.25f);
        on.setOnCheckedChangeListener((v, now) -> { mOn = now; draw(); mChanged.now(now); });
        LinearLayout.LayoutParams right = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        right.rightMargin = dp(10);
        if (!mLookOnly)
            head.addView(on, right);
        page.addView(head);

        LinearLayout rows = new LinearLayout(mActivity);
        rows.setOrientation(LinearLayout.VERTICAL);
        rows.addView(row("place", 0, 62, new String[] { "over", "top", "free" }));
        rows.addView(row("size", 1, 48, new String[] { "small", "medium", "large" }));
        rows.addView(row("colour", 3, 48, new String[] { "white", "yellow", "blue" }));
        rows.addView(row("ground", 2, 48, new String[] { "none", "light", "half", "dark" }));
        LinearLayout foot = new LinearLayout(mActivity);
        foot.setGravity(Gravity.CENTER_VERTICAL);
        foot.addView(text(say("all"), 14, SOFT), new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1));
        TextView again = text(say("again"), 15, YELLOW);
        again.setGravity(Gravity.CENTER);
        again.setMinHeight(dp(48));
        again.setPadding(dp(12), 0, 0, 0);
        again.setOnClickListener(v -> { mLook.again(); changed(); });
        foot.addView(again);
        rows.addView(foot);

        Scene scene = new Scene();
        mDraws.add(scene::invalidate);
        mDraws.add(() -> {
            rows.setAlpha(mOn ? 1f : 0.45f);
        });
        if (wide) {
            LinearLayout both = new LinearLayout(mActivity);
            both.addView(scene, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1.1f));
            LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1);
            p.leftMargin = dp(20);
            both.addView(rows, p);
            page.addView(both);
        } else {
            LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            p.bottomMargin = dp(12);
            page.addView(scene, p);
            page.addView(rows);
        }
    }

    private TextView text(String words, int size, int colour)
    {
        TextView t = new TextView(mActivity);
        t.setText(words);
        t.setTextSize(size);
        t.setTextColor(colour);
        t.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        return t;
    }

    private View row(String name, int key, int tall, String[] names)
    {
        LinearLayout row = new LinearLayout(mActivity);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(0, 0, 0, dp(9));
        row.addView(text(say(name), 15, SOFT), new LinearLayout.LayoutParams(dp(92), ViewGroup.LayoutParams.WRAP_CONTENT));
        for (int i = 0; i < names.length; i++) {
            final int n = i;
            Choice c = new Choice(key, i, say(names[i]));
            c.setContentDescription(say(name) + ": " + say(names[i]));
            c.setOnClickListener(v -> { if (!mOn) return; mLook.set[key] = n; changed(); });
            LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(0, dp(tall), 1);
            p.leftMargin = i == 0 ? 0 : dp(6);
            row.addView(c, p);
            mDraws.add(() -> { c.setSelected(mLook.set[key] == n); c.invalidate(); });
        }
        return row;
    }

    // ------------------------------------------------- one choice, drawn

    private final class Choice extends View
    {
        private final int mKey, mN;
        private final String mName;
        private final Paint mPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final GradientDrawable mBack = new GradientDrawable();

        Choice(int key, int n, String name)
        {
            super(mActivity);
            mKey = key;
            mN = n;
            mName = name;
            mBack.setCornerRadius(dp(11));
            setBackground(mBack);
            setFocusable(true);
        }

        @Override protected void onDraw(Canvas c)
        {
            boolean mine = isSelected();
            mBack.setColor(mine ? CHOSEN : CARD);
            mBack.setStroke(dp(2), mine ? YELLOW : isFocused() ? SOFT : CARD);
            float w = getWidth(), h = getHeight(), x = w / 2, y = h / 2;
            mPaint.setTextAlign(Paint.Align.CENTER);
            mPaint.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
            mPaint.clearShadowLayer();
            if (mKey == 0) {
                float l = x - dp(21), t = dp(8);
                box(c, l, t, l + dp(42), t + dp(28), 4, 0xFF79C667);
                box(c, l + dp(2), t + dp(19), l + dp(40), t + dp(26), 1, 0xFFFDFDF6);
                float at = t + dp(mN == 0 ? 12 : mN == 1 ? 2 : 7);
                box(c, l + dp(6), at, l + dp(36), at + dp(5), 1, 0xFF1B1B1B);
                if (mN == 2) {
                    mPaint.setStyle(Paint.Style.STROKE);
                    mPaint.setStrokeWidth(dp(1));
                    c.drawRect(l + dp(3), at - dp(3), l + dp(39), at + dp(8), mPaint);
                    mPaint.setStyle(Paint.Style.FILL);
                }
                mPaint.setColor(Color.WHITE);
                mPaint.setTextSize(dp(14));
                float wide = mPaint.measureText(mName), room = w - dp(8);
                if (wide > room)
                    mPaint.setTextSize(dp(14) * room / wide);
                c.drawText(mName, x, h - dp(9), mPaint);
            } else if (mKey == 1) {
                mPaint.setColor(Color.WHITE);
                mPaint.setTextSize(dp(14 + 6 * mN));
                c.drawText("Aa", x, y - (mPaint.ascent() + mPaint.descent()) / 2, mPaint);
            } else if (mKey == 3) {
                mPaint.setColor(Look.COLOURS[mN]);
                c.drawCircle(x, y, dp(12), mPaint);
            } else {
                float l = x - Math.min(dp(22), x - dp(5)), r = 2 * x - l, t = y - dp(13), b = y + dp(13);
                c.save();
                c.clipRect(l, t, r, b);
                c.drawColor(0xFF79C667);
                mPaint.setColor(0xFFE6CF95);
                mPaint.setStrokeWidth(dp(6));
                for (float s = l - dp(26); s < r + dp(26); s += dp(17))
                    c.drawLine(s, b + dp(4), s + dp(34), t - dp(4), mPaint);
                c.drawColor(Look.GROUNDS[mN] << 24);
                c.restore();
                mPaint.setColor(Color.WHITE);
                mPaint.setTextSize(dp(14));
                mPaint.setShadowLayer(dp(2), 0, dp(1), 0xFF000000);
                c.drawText("Aa", x, y - (mPaint.ascent() + mPaint.descent()) / 2, mPaint);
            }
        }

        private void box(Canvas c, float l, float t, float r, float b, int round, int colour)
        {
            mPaint.setColor(colour);
            c.drawRoundRect(l, t, r, b, dp(round), dp(round), mPaint);
        }
    }

    // ------------------------------------------------- the small game

    private final class Scene extends View
    {
        private final Paint mPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final TextPaint mText = new TextPaint(Paint.ANTI_ALIAS_FLAG);
        private final Path mRound = new Path();
        private int mLine = 0;
        private float mFromY, mStart, mFree = 1;
        private boolean mMoved;

        Scene()
        {
            super(mActivity);
            setFocusable(true);
            setContentDescription(say("tap"));
            setOnClickListener(v -> { mLine = (mLine + 1) % 3; invalidate(); });
        }

        @Override protected void onMeasure(int wide, int tall)
        {
            int w = MeasureSpec.getSize(wide);
            setMeasuredDimension(w, w * 2 / 3);
        }

        @Override public boolean onTouchEvent(MotionEvent e)
        {
            if (mLook.place() != Look.FREE || !mOn)
                return super.onTouchEvent(e);
            switch (e.getActionMasked()) {
                case MotionEvent.ACTION_DOWN:
                    getParent().requestDisallowInterceptTouchEvent(true);
                    mFromY = e.getY();
                    mStart = mLook.set[4];
                    mMoved = false;
                    return true;
                case MotionEvent.ACTION_MOVE:
                    float d = e.getY() - mFromY;
                    mMoved |= Math.abs(d) > dp(5);
                    if (mMoved) {
                        mLook.set[4] = Math.max(0, Math.min(1000, Math.round(mStart + d * 1000 / mFree)));
                        invalidate();
                    }
                    return true;
                case MotionEvent.ACTION_UP:
                case MotionEvent.ACTION_CANCEL:
                    if (mMoved)
                        changed();
                    else if (e.getActionMasked() == MotionEvent.ACTION_UP)
                        performClick();
                    return true;
            }
            return true;
        }

        private void rect(Canvas c, int colour, float l, float t, float r, float b)
        {
            mPaint.setColor(colour);
            c.drawRect(l, t, r, b, mPaint);
        }

        private void dot(Canvas c, int colour, float x, float y, float r)
        {
            mPaint.setColor(colour);
            c.drawCircle(x, y, r, mPaint);
        }

        private StaticLayout words(String text, double width, Layout.Alignment align)
        {
            return new StaticLayout(text, mText, (int) width, align, 1f, 0f, false);
        }

        @Override protected void onDraw(Canvas c)
        {
            float w = getWidth(), h = getHeight();
            mRound.reset();
            mRound.addRoundRect(new RectF(0, 0, w, h), dp(14), dp(14), Path.Direction.CW);
            c.save();
            c.clipPath(mRound);
            c.save();
            // Drawn on 320 x 240, the middle of it in sight.
            c.scale(w / 320, w / 320);
            c.translate(0, -13);
            rect(c, 0xFF79C667, 0, 0, 320, 240);
            rect(c, 0xFF4F9F56, 0, 0, 320, 58);
            float[][] trees = { { 20, 40, 30 }, { 70, 30, 32 }, { 270, 34, 34 }, { 314, 46, 28 } };
            for (float[] t : trees) dot(c, 0xFF2F7A45, t[0], t[1], t[2]);
            for (float[] t : trees) dot(c, 0xFF3F9152, t[0] - 6, t[1] - 9, t[2] * 0.6f);
            Path path = new Path();
            path.moveTo(130, 240); path.cubicTo(130, 170, 150, 150, 150, 90); path.lineTo(190, 90); path.cubicTo(190, 150, 220, 170, 220, 240); path.close();
            mPaint.setColor(0xFFE6CF95); c.drawPath(path, mPaint);
            rect(c, 0xFFF4EAD2, 110, 30, 200, 92);
            Path roof = new Path();
            roof.moveTo(100, 38); roof.lineTo(155, 4); roof.lineTo(210, 38); roof.close();
            mPaint.setColor(0xFFD9553F); c.drawPath(roof, mPaint);
            rect(c, 0xFF7A4A2C, 146, 60, 166, 92);
            rect(c, 0xFF8FD3EE, 118, 54, 136, 70);
            rect(c, 0xFF8FD3EE, 176, 54, 194, 70);
            rect(c, 0xFFFFFFFF, 149, 102, 171, 122);
            rect(c, 0xFF7F9B63, 157, 102, 163, 122);
            dot(c, 0xFF8F8A86, 160, 93, 12);
            dot(c, 0xFFF0C39C, 160, 97, 9.5f);
            dot(c, 0xFF000000, 156, 97, 1.5f);
            dot(c, 0xFF000000, 164, 97, 1.5f);
            rect(c, 0xFF2B2B3D, 151, 170, 158, 178);
            rect(c, 0xFF2B2B3D, 162, 170, 169, 178);
            rect(c, 0xFF3A6FD1, 149, 150, 171, 170);
            dot(c, 0xFF5B3422, 160, 141, 11);
            mPaint.setColor(0xFFE8453C);
            c.drawArc(new RectF(148, 128, 172, 152), 180, 180, true, mPaint);
            c.restore();

            // The game's own box.
            float edge = w * 0.015f, top = h * 0.71f, bottom = h * 0.98f;
            mPaint.setColor(0xFF41506E);
            c.drawRoundRect(edge, top, w - edge, bottom, w * 0.024f, w * 0.024f, mPaint);
            mPaint.setColor(0xFFFDFDF6);
            c.drawRoundRect(edge + w * 0.01f, top + w * 0.01f, w - edge - w * 0.01f, bottom - w * 0.01f, w * 0.016f, w * 0.016f, mPaint);
            mText.setTypeface(Typeface.MONOSPACE);
            mText.setColor(0xFF333333);
            mText.clearShadowLayer();
            float px = h * 0.07f;
            StaticLayout own;
            do {
                mText.setTextSize(px);
                own = words(LINES.get(mFrom)[mLine], w * 0.91, Layout.Alignment.ALIGN_NORMAL);
                px *= 0.94f;
            } while (own.getHeight() > (bottom - top) * 0.82f && px > 4);
            c.save();
            c.translate(w * 0.045f, top + (bottom - top - own.getHeight()) / 2);
            own.draw(c);
            c.restore();

            boolean free = mLook.place() == Look.FREE;
            float gap = h * 0.012f, y = 0, tall = 0;
            if (mOn) {
                float size = (float) (h * mLook.size());
                mText.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
                mText.setTextSize(size);
                mText.setColor(mLook.colour());
                mText.setShadowLayer(3f, 0f, 1f, 0xCC000000);
                StaticLayout sub = words(LINES.get(mTo)[mLine], w * 0.97 - size * 1.4, Layout.Alignment.ALIGN_CENTER);
                float wide = 0;
                for (int i = 0; i < sub.getLineCount(); i++) wide = Math.max(wide, sub.getLineWidth(i));
                wide += size * 1.4f;
                tall = sub.getHeight() + size * 0.55f;
                mFree = Math.max(1, top - 2 * gap - tall);
                y = free ? (float) (gap + mFree * mLook.height()) : mLook.place() == Look.TOP ? gap : top - gap - tall;
                mPaint.setColor(mLook.ground());
                float l = (w - wide) / 2;
                c.drawRoundRect(l, y, l + wide, y + tall, size * 0.4f, size * 0.4f, mPaint);
                if (free) {
                    mPaint.setStyle(Paint.Style.STROKE);
                    mPaint.setStrokeWidth(dp(2));
                    mPaint.setColor(YELLOW);
                    c.drawRoundRect(l - dp(2), y - dp(2), l + wide + dp(2), y + tall + dp(2), size * 0.5f, size * 0.5f, mPaint);
                    mPaint.setStyle(Paint.Style.FILL);
                }
                c.save();
                c.translate((w - sub.getWidth()) / 2f, y + size * 0.25f);
                sub.draw(c);
                c.restore();
            }
            // What the finger can do here, where the subtitle is not.
            if (mOn && mLook.place() != Look.TOP) {
                String tip = say(free ? "drag" : "tap");
                mText.clearShadowLayer();
                mText.setColor(Color.WHITE);
                mText.setTextSize(dp(13));
                float tw = mText.measureText(tip) + dp(16), th = dp(24), ty = free && mLook.height() < 0.4 ? top - th - dp(8) : dp(8);
                mPaint.setColor(0x99000000);
                c.drawRoundRect(w - tw - dp(8), ty, w - dp(8), ty + th, dp(9), dp(9), mPaint);
                c.drawText(tip, w - tw, ty + dp(17), mText);
            }
            c.restore();
        }
    }
}
