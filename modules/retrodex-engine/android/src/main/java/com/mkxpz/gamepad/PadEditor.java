package com.mkxpz.gamepad;

import android.annotation.SuppressLint;
import android.app.AlertDialog;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.DashPathEffect;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Rect;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import com.mkxpz.R;

import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * "Button layout": the player drags the on-screen buttons where they are
 * comfortable. Drawn over the game, for RPG Maker, GBA and DS games alike
 * ({@link PadLayout} has the rules). The iPhone twin is ios/RetrodexPadEditor.mm.
 *
 * <p>When a DS game turns, the owner calls {@link #show} with the layout of
 * the other orientation: what was not saved yet waits in {@link #drafts}.</p>
 *
 * <p>DS games have a second page, for the two screens ({@link DsScreens});
 * so has a game played with the phone upright, for its one picture.
 * There the page draws the game itself, from a picture taken when it opened:
 * the real one stands still, and would stay where it was.</p>
 */
@SuppressLint("ViewConstructor")
public class PadEditor extends FrameLayout
{
    public interface OnCloseListener
    {
        void onClose();
    }

    private static final int BACK = 0xFF1B1340, RAISED = 0xFF261B57, BORDER = 0xFF33266E, PRIMARY = 0xFF7A62F0;
    private static final int ACCENT = 0xFF7CFFC4, DARK = 0xFF160B3A, SOFT = 0xFFB9B0E0, BAD = 0xFFFF7A8A, BAD_FILL = 0xFF7D2036;
    private static final int KEY_FILL = 0xEB2B2060, CHOSEN = 0xFF5B3FD9, DISTANCE = 0xFFFFD166;

    private final PadStore store;
    private final OnCloseListener onClose;
    private final float dp;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);

    private String kind;
    private PadLayout pad;
    /** The screens of a DS game, or the picture of an upright game; null for the others. */
    private DsScreens screens;
    /** The page of the screens is in front, not the one of the buttons. */
    private boolean onScreens;
    private int screen = DsScreens.BOTH;
    /** The game, one screen above the other. */
    private Bitmap picture;
    /** Not saved yet, by kind. */
    private final Map<String, String> drafts = new HashMap<>();
    private List<String> selected;

    private int pointer = -1;
    private boolean moved;
    private float downX, downY, offX, offY;

    private final ScrollView panel;
    private final LinearLayout content;
    private final TextView note;
    private boolean small;
    private AlertDialog dialog;
    private final Runnable hideNote;

    public PadEditor(Context context, OnCloseListener onClose)
    {
        super(context);
        this.onClose = onClose;
        store = new PadStore(context);
        dp = context.getResources().getDisplayMetrics().density;
        setWillNotDraw(false);
        setClickable(true);
        setLayoutDirection(View.LAYOUT_DIRECTION_LTR);

        panel = new ScrollView(context);
        panel.setBackground(box(BACK, PRIMARY, 14));
        content = new LinearLayout(context);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(px(10), px(8), px(10), px(10));
        panel.addView(content);

        note = new TextView(context);
        note.setTextColor(0xFFFFFFFF);
        note.setTextSize(14);
        note.setGravity(Gravity.CENTER);
        note.setPadding(px(14), px(8), px(14), px(8));
        note.setBackground(box(DARK, ACCENT, 12));
        note.setVisibility(GONE);
        hideNote = () -> note.setVisibility(GONE);
        addView(panel);
        LayoutParams lp = new LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT, Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
        lp.setMargins(px(24), 0, px(24), px(28));
        addView(note, lp);
    }

    /** Opens on this layout (its buttons where the app puts them), or goes on with it after a turn. */
    public void show(String kind, PadLayout pad, DsScreens screens)
    {
        keepDraft();
        this.kind = kind;
        this.pad = pad;
        if (this.screens == null && screens != null)
            onScreens = true; // the first time
        this.screens = screens;
        store.loadOptions(pad);
        String draft = drafts.get(kind);
        pad.load(draft != null ? draft : store.load(kind));
        if (screens != null) {
            String place = drafts.get(PadStore.screens(kind));
            screens.load(place != null ? place : store.load(PadStore.screens(kind)));
        }
        selected = null;
        screen = unpicked();
        pointer = -1;
        panel.setVisibility(VISIBLE);
        fill();
        invalidate();
    }

    /** Upright what is not picked is both screens; sideways the big one, the only one worth resizing there. */
    private int unpicked()
    {
        if (alone())
            return DsScreens.UPPER;
        return screens != null && pad.width > pad.height ? screens.main() : DsScreens.BOTH;
    }

    /** What the game shows now, to draw it where the player puts it. */
    public void setPicture(Bitmap picture)
    {
        this.picture = picture;
        invalidate();
    }

    /** One picture to place, not the two screens of a DS. */
    private boolean alone() { return screens != null && screens.count == 1; }

    private void keepDraft()
    {
        if (pad == null)
            return;
        if (pointer >= 0) {
            pointer = -1;
            if (onScreens)
                screens.end();
            else
                pad.end();
        }
        keepDraft(kind, pad.save());
        if (screens != null)
            keepDraft(PadStore.screens(kind), screens.save());
    }

    private void keepDraft(String name, String now)
    {
        if (now.equals(store.load(name)))
            drafts.remove(name);
        else
            drafts.put(name, now);
    }

    // ----------------------------------------------------------------- panel

    private int px(float v) { return Math.round(v * dp); }

    private GradientDrawable box(int fill, int stroke, float radius)
    {
        GradientDrawable d = new GradientDrawable();
        d.setColor(fill);
        d.setCornerRadius(radius * dp);
        d.setStroke(px(1.5f), stroke);
        return d;
    }

    private Button button(String text, int fill, int ink, int stroke, Runnable action)
    {
        Button b = new Button(getContext());
        b.setText(text);
        b.setAllCaps(false);
        b.setTextSize(13);
        b.setTypeface(Typeface.DEFAULT_BOLD);
        b.setTextColor(ink);
        b.setMaxLines(2);
        b.setEllipsize(TextUtils.TruncateAt.END);
        b.setBackground(box(fill, stroke, 10));
        b.setStateListAnimator(null);
        b.setPadding(px(6), 0, px(6), 0);
        b.setMinimumWidth(0);
        b.setMinWidth(0);
        b.setMinimumHeight(0);
        b.setMinHeight(0);
        b.setOnClickListener(v -> action.run());
        return b;
    }

    private Button plain(int text, boolean enabled, Runnable action)
    {
        Button b = button(getContext().getString(text), RAISED, 0xFFFFFFFF, BORDER, action);
        b.setEnabled(enabled);
        b.setAlpha(enabled ? 1 : 0.4f);
        return b;
    }

    private Button option(String text, boolean on, Runnable flip)
    {
        Button b = button((on ? "● " : "○ ") + text, RAISED, on ? ACCENT : 0xFFFFFFFF, on ? ACCENT : BORDER, () -> {
            flip.run();
            store.saveOptions(pad);
            selected = null;
            fill();
            invalidate();
        });
        b.setContentDescription(text + ", " + getContext().getString(on ? R.string.pad_on : R.string.pad_off));
        return b;
    }

    private void row(View... views)
    {
        LinearLayout row = new LinearLayout(getContext());
        row.setGravity(Gravity.CENTER_VERTICAL);
        for (int i = 0; i < views.length; i++) {
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, px(38), 1);
            lp.leftMargin = i == 0 ? 0 : px(6);
            row.addView(views[i], lp);
        }
        add(row);
    }

    private void add(View v)
    {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = content.getChildCount() == 0 ? 0 : px(6);
        content.addView(v, lp);
    }

    private TextView text(String s, float size, int color)
    {
        TextView t = new TextView(getContext());
        t.setText(s);
        t.setTextSize(size);
        t.setTextColor(color);
        return t;
    }

    private String name(String id)
    {
        if (id.equals(PadLayout.DPAD))
            return getContext().getString(R.string.pad_cross);
        if (id.equals(PadLayout.MENU))
            return getContext().getString(R.string.pad_menu_button);
        if (id.equals(PadLayout.SAVE))
            return getContext().getString(R.string.pad_quick_save_button);
        if (id.equals(PadLayout.LOAD))
            return getContext().getString(R.string.pad_quick_load_button);
        return sign(id);
    }

    /** What is drawn on the button. */
    private static String sign(String id)
    {
        switch (id) {
            case PadLayout.SPEED: return "1x";
            case PadLayout.SWAP: return "⇄";
            case PadLayout.MENU: return "≡";
            case PadLayout.SAVE: return "↓";
            case PadLayout.LOAD: return "↺";
            default: return id;
        }
    }

    private void fill()
    {
        Context c = getContext();
        content.removeAllViews();

        LinearLayout head = new LinearLayout(c);
        head.setGravity(Gravity.CENTER_VERTICAL);
        TextView title = text(c.getString(screens != null ? alone() ? R.string.pad_screen_head : R.string.pad_screens_head : R.string.pad_title), 16, 0xFFFFFFFF);
        title.setTypeface(Typeface.DEFAULT_BOLD);
        head.addView(title, small ? new LinearLayout.LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT)
                                  : new LinearLayout.LayoutParams(0, LayoutParams.WRAP_CONTENT, 1));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(LayoutParams.WRAP_CONTENT, px(34));
        lp.leftMargin = px(10);
        head.addView(plain(small ? R.string.pad_more : R.string.pad_less, true, () -> {
            small = !small;
            fill();
        }), lp);
        boolean wide = onScreens && pad.width > pad.height;
        if (small || !wide)
            add(head);
        placePanel();
        if (small)
            return;
        if (screens != null) {
            Button one = tab(alone() ? R.string.pad_tab_screen : R.string.pad_tab_screens, true), two = tab(R.string.pad_tab_buttons, false);
            if (onScreens) {
                fillScreens(one, two, wide);
                return;
            }
            row(one, two);
        } else {
            add(text(c.getString(R.string.pad_hint), 12.5f, SOFT));
        }

        // Size of what is picked, or of every button.
        LinearLayout size = new LinearLayout(c);
        size.setGravity(Gravity.CENTER_VERTICAL);
        String who = selected == null ? c.getString(R.string.pad_all)
            : selected.size() > 1 ? TextUtils.join(" ", selected) : name(selected.get(0));
        addName(size, who);
        addSizes(size, percent(), () -> resize(-10), () -> resize(10));
        if (selected != null) {
            Button one = plain(R.string.pad_restore, !pad.isHome(selected), () -> {
                if (!pad.reset(selected))
                    say(c.getString(R.string.pad_taken));
                changed();
            });
            one.setTextSize(12);
            LinearLayout.LayoutParams op = new LinearLayout.LayoutParams(px(84), px(38));
            op.leftMargin = px(6);
            size.addView(one, op);
        }
        add(size);

        row(option(c.getString(R.string.pad_guides), pad.guides, () -> pad.guides = !pad.guides),
            option(c.getString(R.string.pad_snap), pad.snap, () -> pad.snap = !pad.snap));
        row(option(c.getString(R.string.pad_mirror), pad.mirror, () -> pad.mirror = !pad.mirror),
            option(c.getString(R.string.pad_group, pad.key("X") != null ? "ABXY" : "A B"), pad.group, () -> pad.group = !pad.group));
        row(plain(R.string.pad_undo, pad.canUndo(), () -> {
                pad.undo();
                changed();
            }),
            plain(R.string.pad_restore_all, !pad.isHome(null), () -> {
                pad.reset(null);
                selected = null;
                changed();
                say(c.getString(R.string.pad_restored));
            }));
        row(plain(R.string.pad_quit, true, this::back),
            button(c.getString(R.string.pad_save), ACCENT, DARK, ACCENT, this::save));
    }

    private void addName(LinearLayout row, String who)
    {
        TextView label = text(who, 14, 0xFFFFFFFF);
        label.setTypeface(Typeface.DEFAULT_BOLD);
        label.setMaxLines(2);
        row.addView(label, new LinearLayout.LayoutParams(0, LayoutParams.WRAP_CONTENT, 1));
    }

    private void addSizes(LinearLayout row, String now, Runnable smaller, Runnable bigger)
    {
        Button less = button("−", RAISED, 0xFFFFFFFF, BORDER, smaller);
        less.setTextSize(20);
        less.setContentDescription(getContext().getString(R.string.pad_smaller));
        row.addView(less, new LinearLayout.LayoutParams(px(42), px(38)));
        TextView percent = text(now, 13, 0xFFFFFFFF);
        percent.setGravity(Gravity.CENTER);
        row.addView(percent, new LinearLayout.LayoutParams(px(48), LayoutParams.WRAP_CONTENT));
        Button more = button("+", RAISED, 0xFFFFFFFF, BORDER, bigger);
        more.setTextSize(20);
        more.setContentDescription(getContext().getString(R.string.pad_bigger));
        row.addView(more, new LinearLayout.LayoutParams(px(42), px(38)));
    }

    private Button tab(int text, boolean forScreens)
    {
        boolean on = onScreens == forScreens;
        Button b = button(getContext().getString(text), on ? CHOSEN : RAISED, 0xFFFFFFFF, on ? ACCENT : BORDER, () -> {
            onScreens = forScreens;
            selected = null;
            screen = unpicked();
            note.setVisibility(GONE);
            changed();
        });
        b.setSelected(on);
        return b;
    }

    /** The page of the two screens; {@code wide}: a strip at the top of a phone held sideways. */
    private void fillScreens(Button one, Button two, boolean wide)
    {
        Context c = getContext();
        LinearLayout size = new LinearLayout(c);
        size.setGravity(Gravity.CENTER_VERTICAL);
        if (wide) {
            for (Button b : new Button[] { one, two }) {
                LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, px(38), 1);
                lp.rightMargin = px(6);
                size.addView(b, lp);
            }
        } else {
            row(one, two);
        }
        boolean alone = alone();
        addName(size, c.getString(alone ? R.string.pad_picture
            : screen == DsScreens.BOTH ? R.string.pad_both : screen == DsScreens.UPPER ? R.string.pad_upper : R.string.pad_touch));
        Button flip = plain(R.string.pad_flip, true, () -> {
            screens.flip();
            if (wide)
                screen = unpicked();
            changed();
        });
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(px(76), px(38));
        lp.rightMargin = px(6);
        if (!alone)
            size.addView(flip, lp);
        addSizes(size, screens.percent(screen) + "%", () -> resizeScreen(-5), () -> resizeScreen(5));
        add(size);
        Button lines = option(c.getString(R.string.pad_guides), pad.guides, () -> pad.guides = !pad.guides);
        Button snap = option(c.getString(R.string.pad_snap), pad.snap, () -> pad.snap = !pad.snap);
        // Sideways the two are not alike: one is big, the other small.
        if (wide || alone)
            row(lines, snap);
        else
            row(lines, snap, option(c.getString(R.string.pad_mirror), screens.isMirror(), () -> screens.setMirror(!screens.isMirror())));
        row(plain(R.string.pad_undo, screens.canUndo(), () -> {
                screens.undo();
                if (wide)
                    screen = unpicked();
                changed();
            }),
            plain(R.string.pad_restore, !screens.isHome(), () -> {
                screens.reset();
                if (wide)
                    screen = unpicked();
                changed();
                say(c.getString(alone ? R.string.pad_picture_restored : R.string.pad_screens_restored));
            }),
            plain(R.string.pad_quit, true, this::back),
            button(c.getString(R.string.pad_save), ACCENT, DARK, ACCENT, this::save));
    }

    private void resizeScreen(int percent)
    {
        int answer = screens.resize(screen, percent);
        if (answer != DsScreens.DONE)
            say(getContext().getString(answer == DsScreens.TOO_SMALL ? R.string.pad_screen_small
                : answer == DsScreens.TOO_BIG ? R.string.pad_screen_big : R.string.pad_screen_room));
        changed();
    }

    private String percent()
    {
        int size = -1;
        for (PadLayout.Key k : pad.keys)
            if (selected == null || selected.contains(k.id)) {
                if (size >= 0 && size != k.size)
                    return "…"; // not all the same
                size = k.size;
            }
        return size + "%";
    }

    private void placePanel()
    {
        boolean portrait = pad.height > pad.width;
        LayoutParams lp = new LayoutParams(small ? LayoutParams.WRAP_CONTENT : Math.min(px(312), (int) (pad.width * 0.94)), LayoutParams.WRAP_CONTENT,
            portrait || small ? Gravity.TOP | Gravity.CENTER_HORIZONTAL : Gravity.CENTER);
        // Away from the camera hole at the top of an upright phone.
        lp.topMargin = portrait ? px(36) : px(6);
        lp.bottomMargin = portrait ? 0 : px(6);
        if (onScreens) {
            // Upright over the buttons, sideways a strip: the corners of the screens stay free.
            lp.gravity = (portrait ? Gravity.BOTTOM : Gravity.TOP) | Gravity.CENTER_HORIZONTAL;
            lp.topMargin = lp.bottomMargin = px(portrait ? 14 : 6);
            if (!portrait && !small)
                lp.width = Math.min(px(640), (int) (pad.width * 0.96));
        }
        panel.setLayoutParams(lp);
        // The note keeps clear of the panel.
        LayoutParams np = (LayoutParams) note.getLayoutParams();
        np.gravity = (onScreens && portrait ? Gravity.TOP : Gravity.BOTTOM) | Gravity.CENTER_HORIZONTAL;
        np.topMargin = onScreens && portrait ? px(60) : 0;
        note.setLayoutParams(np);
    }

    private void changed()
    {
        fill();
        invalidate();
    }

    private void resize(int percent)
    {
        String pair = pad.resize(selected, percent);
        if (pair != null) {
            String[] id = pair.split("\\|");
            say(getContext().getString(R.string.pad_no_room, name(id[0]), name(id[1])));
        }
        changed();
    }

    private void say(String text)
    {
        note.setText(text);
        note.setVisibility(VISIBLE);
        note.announceForAccessibility(text);
        removeCallbacks(hideNote);
        postDelayed(hideNote, 3500);
    }

    // --------------------------------------------------------------- closing

    private void save()
    {
        keepDraft();
        for (Map.Entry<String, String> d : drafts.entrySet())
            if (!store.save(d.getKey(), d.getValue())) {
                say(getContext().getString(R.string.pad_not_saved));
                return;
            }
        close();
    }

    /** The Back button or gesture, and "Exit": asks when something is not saved. */
    public void back()
    {
        if (dialog != null && dialog.isShowing())
            return;
        keepDraft();
        if (drafts.isEmpty()) {
            close();
            return;
        }
        dialog = new AlertDialog.Builder(getContext(), android.R.style.Theme_Material_Dialog_Alert)
            .setTitle(R.string.pad_save_ask)
            .setPositiveButton(R.string.pad_save, (d, w) -> save())
            .setNegativeButton(R.string.pad_discard, (d, w) -> close())
            .setNeutralButton(R.string.pad_go_on, null)
            .show();
    }

    private void close()
    {
        removeCallbacks(hideNote);
        if (dialog != null)
            dialog.dismiss();
        ViewGroup parent = (ViewGroup) getParent();
        if (parent != null)
            parent.removeView(this);
        onClose.onClose();
    }

    // --------------------------------------------------------------- dragging

    @SuppressLint("ClickableViewAccessibility")
    @Override
    public boolean onTouchEvent(MotionEvent e)
    {
        switch (e.getActionMasked())
        {
            case MotionEvent.ACTION_DOWN: {
                if (onScreens) {
                    int hit = screens.pick(e.getX(), e.getY(), screen);
                    screen = hit == DsScreens.BOTH ? unpicked() : hit;
                    changed();
                    if (hit == DsScreens.BOTH)
                        return true;
                    pointer = e.getPointerId(0);
                    moved = false;
                    downX = e.getX();
                    downY = e.getY();
                    screens.guides = pad.guides;
                    screens.snap = pad.snap;
                    screens.begin(screen, screens.onCorner(screen, downX, downY));
                    return true;
                }
                String id = pad.pick(e.getX(), e.getY());
                if (id == null) {
                    selected = null;
                    changed();
                    return true;
                }
                pointer = e.getPointerId(0);
                moved = false;
                selected = pad.begin(id);
                downX = e.getX();
                downY = e.getY();
                offX = (float) pad.startBox().x() - downX;
                offY = (float) pad.startBox().y() - downY;
                invalidate();
                return true;
            }
            case MotionEvent.ACTION_MOVE: {
                int i = pointer < 0 ? -1 : e.findPointerIndex(pointer);
                if (i < 0)
                    return true;
                if (!moved && Math.hypot(e.getX(i) - downX, e.getY(i) - downY) < 5 * dp)
                    return true;
                if (!moved) {
                    moved = true;
                    panel.setVisibility(INVISIBLE);
                    note.setVisibility(GONE);
                }
                if (onScreens)
                    screens.move(e.getX(i) - downX, e.getY(i) - downY);
                else
                    pad.move(e.getX(i) + offX, e.getY(i) + offY);
                invalidate();
                return true;
            }
            case MotionEvent.ACTION_POINTER_UP:
                if (e.getPointerId(e.getActionIndex()) == pointer)
                    drop();
                return true;
            case MotionEvent.ACTION_UP:
            case MotionEvent.ACTION_CANCEL:
                drop();
                return true;
        }
        return true;
    }

    private void drop()
    {
        if (pointer < 0)
            return;
        pointer = -1;
        if (onScreens) {
            panel.setVisibility(VISIBLE);
            if (!screens.end())
                say(getContext().getString(R.string.pad_screen_covered));
            changed();
            return;
        }
        String pair = pad.end();
        panel.setVisibility(VISIBLE);
        if (pair != null) {
            String[] id = pair.split("\\|");
            say(getContext().getString(R.string.pad_covered, name(selected.contains(id[0]) ? id[1] : id[0])));
        } else if (moved && overTouch()) {
            say(getContext().getString(R.string.pad_over_touch));
        }
        changed();
    }

    private boolean overTouch()
    {
        if (screens == null || alone())
            return false;
        // A button over the touch screen is allowed, with a note.
        RectF touch = rect(screens.get(DsScreens.TOUCH));
        for (PadLayout.Key k : pad.keys)
            if (selected.contains(k.id) && RectF.intersects(touch, rect(k, -4 * dp)))
                return true;
        return false;
    }

    // --------------------------------------------------------------- drawing

    private RectF rect(PadLayout.Key k, float grow)
    {
        return new RectF((float) (k.x - k.w / 2) - grow, (float) (k.y - k.h / 2) - grow, (float) (k.x + k.w / 2) + grow, (float) (k.y + k.h / 2) + grow);
    }

    @Override
    protected void onDraw(Canvas c)
    {
        if (pad == null)
            return;
        if (screens != null)
            drawScreens(c);
        if (!onScreens)
            c.drawColor(0x9E0F0A24);
        float w = (float) pad.width, h = (float) pad.height, step = (float) (20 * pad.unit);
        paint.setPathEffect(null);
        paint.setStyle(Paint.Style.STROKE);
        if (pad.guides) {
            paint.setColor(0x297A62F0);
            paint.setStrokeWidth(1);
            for (float x = w / 2 % step; x < w; x += step)
                c.drawLine(x, 0, x, h, paint);
            for (float y = h / 2 % step; y < h; y += step)
                c.drawLine(0, y, w, y, paint);
        }
        if (onScreens) {
            // The buttons stay in sight, for the measures.
            c.saveLayerAlpha(0, 0, w, h, 0x55);
            for (PadLayout.Key k : pad.keys)
                draw(c, k);
            c.restore();
            drawFrames(c);
        } else {
            for (PadLayout.Key k : pad.keys)
                draw(c, k);
        }
        paint.setStyle(Paint.Style.STROKE);
        for (PadLayout.Line l : onScreens ? screens.lines : pad.lines) {
            paint.setColor(l.type == 'd' ? DISTANCE : ACCENT);
            paint.setStrokeWidth((l.type == 'd' ? 3 : 1.5f) * dp);
            paint.setPathEffect(l.dashed ? new DashPathEffect(new float[] { 6 * dp, 5 * dp }, 0) : null);
            float a = (float) l.a, b = (float) l.b, y = (float) l.c;
            if (l.type == 'v')
                c.drawLine(a, 0, a, h, paint);
            else if (l.type == 'h')
                c.drawLine(0, a, w, a, paint);
            else {
                c.drawLine(a, y, b, y, paint);
                c.drawLine(b, y - 6 * dp, b, y + 6 * dp, paint);
            }
        }
        paint.setPathEffect(null);
    }

    private static RectF rect(DsScreens.Rect r)
    {
        return new RectF((float) r.x, (float) r.y, (float) r.right(), (float) r.bottom());
    }

    private void drawScreens(Canvas c)
    {
        c.drawColor(0xFF000000);
        for (int id = 0; id < screens.count; id++) {
            RectF r = rect(screens.get(id));
            if (picture != null) {
                // The two screens of a DS come one above the other.
                int part = picture.getHeight() / screens.count;
                c.drawBitmap(picture, new Rect(0, id * part, picture.getWidth(), (id + 1) * part), r, null);
            } else {
                paint.setPathEffect(null);
                paint.setStyle(Paint.Style.FILL);
                paint.setColor(RAISED);
                c.drawRect(r, paint);
            }
        }
    }

    /** The frame, the name and the corner to pull of each screen; the picked one last, on top. */
    private void drawFrames(Canvas c)
    {
        int last = screen == DsScreens.BOTH ? DsScreens.TOUCH : screen;
        for (int id : alone() ? new int[] { DsScreens.UPPER } : new int[] { 1 - last, last }) {
            RectF r = rect(screens.get(id));
            boolean bad = screens.isBad(id), picked = screen == id;
            if (bad) {
                paint.setStyle(Paint.Style.FILL);
                paint.setColor(0x737D2036);
                c.drawRect(r, paint);
            }
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth((picked ? 3 : 2) * dp);
            paint.setColor(bad ? BAD : picked ? ACCENT : PRIMARY);
            float in = dp;
            c.drawRect(r.left + in, r.top + in, r.right - in, r.bottom - in, paint);

            float s = 30 * dp;
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(bad ? BAD : ACCENT);
            Path corner = new Path();
            corner.addRoundRect(new RectF(r.right - s, r.bottom - s, r.right, r.bottom), new float[] { s / 3, s / 3, 0, 0, 0, 0, 0, 0 }, Path.Direction.CW);
            c.drawPath(corner, paint);
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(3 * dp);
            paint.setColor(DARK);
            float a = s * 0.28f, b = s * 0.68f;
            c.drawLine(r.right - b, r.bottom - a, r.right - a, r.bottom - a, paint);
            c.drawLine(r.right - a, r.bottom - b, r.right - a, r.bottom - a, paint);

            String name = getContext().getString(alone() ? R.string.pad_picture : id == DsScreens.UPPER ? R.string.pad_upper : R.string.pad_touch);
            paint.setTypeface(Typeface.DEFAULT_BOLD);
            paint.setTextAlign(Paint.Align.LEFT);
            paint.setTextSize(13 * dp);
            float x = r.left + 7 * dp, y = r.top + 7 * dp, tall = 22 * dp;
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(DARK);
            c.drawRoundRect(new RectF(x, y, x + paint.measureText(name) + 14 * dp, y + tall), 7 * dp, 7 * dp, paint);
            paint.setColor(0xFFFFFFFF);
            c.drawText(name, x + 7 * dp, y + tall / 2 - (paint.ascent() + paint.descent()) / 2, paint);
        }
    }

    private void draw(Canvas c, PadLayout.Key k)
    {
        boolean bad = pad.isBad(k.id), picked = selected != null && selected.contains(k.id);
        Path shape = new Path();
        RectF r = rect(k, -dp);
        if (k.id.equals(PadLayout.DPAD)) {
            float x = r.width() / 3, y = r.height() / 3, round = 4 * dp;
            shape.addRoundRect(new RectF(r.left, r.top + y, r.right, r.bottom - y), round, round, Path.Direction.CW);
            Path up = new Path();
            up.addRoundRect(new RectF(r.left + x, r.top, r.right - x, r.bottom), round, round, Path.Direction.CW);
            shape.op(up, Path.Op.UNION);
        } else if (k.round) {
            shape.addOval(r, Path.Direction.CW);
        } else {
            shape.addRoundRect(r, r.height() / 3, r.height() / 3, Path.Direction.CW);
        }
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(bad ? BAD_FILL : KEY_FILL);
        c.drawPath(shape, paint);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(2 * dp);
        paint.setColor(bad ? BAD : picked ? ACCENT : PRIMARY);
        c.drawPath(shape, paint);
        if (k.id.equals(PadLayout.DPAD))
            return;
        String label = sign(k.id);
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(0xFFFFFFFF);
        paint.setTypeface(Typeface.DEFAULT_BOLD);
        paint.setTextAlign(Paint.Align.CENTER);
        paint.setTextSize(Math.min(r.height() * (k.round ? 0.42f : 0.5f), r.width() / Math.max(3f, label.length() * 0.8f)));
        c.drawText(label, r.centerX(), r.centerY() - (paint.ascent() + paint.descent()) / 2, paint);
    }
}
