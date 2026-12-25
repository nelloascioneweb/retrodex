package com.mkxpz.gamepad;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Deque;
import java.util.List;

/**
 * Where the two screens of a DS game are, and the rules to move them: snapping
 * and guide lines, sizes, never one over the other nor out of the phone,
 * swapping, undo.
 *
 * <p>No Android classes: the test runs it on a computer. The iPhone has the
 * same rules in ios/RetrodexDsScreens.h, and modules/retrodex-engine/test/pad
 * checks that both give the same answers. Change them together.</p>
 *
 * <p>Only what the player changed is saved, as parts of the display, so it
 * holds on another screen size too: where the two would meet there, both go
 * back to where the app puts them.</p>
 */
public class DsScreens
{
    public static final int UPPER = 0, TOUCH = 1, BOTH = -1;
    /** What {@link #resize} answers. */
    public static final int DONE = 0, TOO_SMALL = 1, TOO_BIG = 2, NO_ROOM = 3;

    private static final String[] NAMES = { "upper", "touch" };
    /** Saved numbers are parts of the display in this many steps. */
    private static final double STEPS = 100000;

    /** Always 4:3, like the screens of the console. */
    public static class Rect
    {
        public double x, y, w;
        public Rect(double x, double y, double w) { this.x = x; this.y = y; this.w = w; }
        Rect(Rect r) { this(r.x, r.y, r.w); }
        public double h() { return w * 0.75; }
        public double right() { return x + w; }
        public double bottom() { return y + h(); }
    }

    public final double width, height, unit;
    public boolean guides = true, snap = true;
    public final List<PadLayout.Line> lines = new ArrayList<>();

    private final Rect[] home = new Rect[2], now = new Rect[2];
    /** Bottom of the camera at the top of the screen; 0 = none. */
    private final double camera;
    private final Deque<String> undo = new ArrayDeque<>();

    // The screen being moved, or made bigger by its corner.
    private int moving = BOTH;
    private boolean sizing, over;
    private Rect start, good;
    private String from;

    public DsScreens(double width, double height, double unit, double camera)
    {
        this.width = width;
        this.height = height;
        this.unit = unit;
        this.camera = camera;
    }

    /** Where the app puts a screen. */
    public void setHome(int id, double x, double y, double w)
    {
        home[id] = new Rect(x, y, w);
        now[id] = new Rect(x, y, w);
    }

    public Rect get(int id) { return now[id]; }

    // ------------------------------------------------------------ saved text

    private static long round(double v) { return (long) Math.floor(v + 0.5); }

    private boolean isHome(int id)
    {
        Rect a = now[id], b = home[id];
        return Math.abs(a.x - b.x) < 0.1 * unit && Math.abs(a.y - b.y) < 0.1 * unit && Math.abs(a.w - b.w) < 0.1 * unit;
    }

    public boolean isHome() { return isHome(UPPER) && isHome(TOUCH); }

    /** What to keep: empty when nothing is changed. */
    public String save()
    {
        StringBuilder s = new StringBuilder();
        for (int i = 0; i < 2; i++) {
            if (isHome(i))
                continue;
            Rect r = now[i];
            s.append(s.length() > 0 ? ";" : "").append(NAMES[i])
                .append(":").append(round((r.x + r.w / 2) / width * STEPS))
                .append(":").append(round((r.y + r.h() / 2) / height * STEPS))
                .append(":").append(round(r.w / width * STEPS));
        }
        return s.toString();
    }

    /** Puts the screens as saved; what cannot be read or does not fit stays where the app puts it. */
    public void load(String text)
    {
        toHome();
        if (text == null)
            return;
        for (String part : text.trim().split(";")) {
            String[] f = part.split(":");
            int id = f.length != 4 ? BOTH : f[0].equals(NAMES[0]) ? UPPER : f[0].equals(NAMES[1]) ? TOUCH : BOTH;
            if (id == BOTH)
                continue;
            try {
                double cx = number(f[1]) / STEPS * width, cy = number(f[2]) / STEPS * height;
                double w = Math.max(smallest(), Math.min(widest(), number(f[3]) / STEPS * width));
                now[id] = inside(new Rect(cx - w / 2, cy - w * 0.375, w));
            } catch (NumberFormatException e) {
                now[id] = new Rect(home[id]);
            }
        }
        if (meet(now[UPPER], now[TOUCH]))
            toHome();
    }

    private static long number(String s)
    {
        if (s.isEmpty() || s.length() > 7)
            throw new NumberFormatException(s);
        for (int i = 0; i < s.length(); i++)
            if (s.charAt(i) < '0' || s.charAt(i) > '9')
                throw new NumberFormatException(s);
        return Long.parseLong(s);
    }

    private void toHome()
    {
        now[UPPER] = new Rect(home[UPPER]);
        now[TOUCH] = new Rect(home[TOUCH]);
    }

    // ------------------------------------------------------------------ room

    private double widest() { return Math.min(width, height / 0.75); }

    /** Never too small to be seen; a screen the app itself makes smaller can stay so. */
    private double smallest()
    {
        return Math.min(Math.min(width, height) * 0.3, Math.min(home[UPPER].w, home[TOUCH].w));
    }

    private Rect inside(Rect r)
    {
        r.x = Math.max(0, Math.min(width - r.w, r.x));
        r.y = Math.max(0, Math.min(height - r.h(), r.y));
        return r;
    }

    private boolean meet(Rect a, Rect b)
    {
        return Math.min(a.right(), b.right()) - Math.max(a.x, b.x) > unit
            && Math.min(a.bottom(), b.bottom()) - Math.max(a.y, b.y) > unit;
    }

    // ---------------------------------------------------------------- moving

    /** The screen at this point; the one already picked first. BOTH = none. */
    public int pick(double x, double y, int picked)
    {
        for (int i = 0; i < 2; i++) {
            int id = picked == BOTH ? 1 - i : i == 0 ? picked : 1 - picked;
            Rect r = now[id];
            if (onCorner(id, x, y) || (x >= r.x && x <= r.right() && y >= r.y && y <= r.bottom()))
                return id;
        }
        return BOTH;
    }

    /** The bottom right corner, which makes a screen bigger or smaller. */
    public boolean onCorner(int id, double x, double y)
    {
        Rect r = now[id];
        return Math.abs(x - r.right() + 12 * unit) < 22 * unit && Math.abs(y - r.bottom() + 12 * unit) < 22 * unit;
    }

    public void begin(int id, boolean corner)
    {
        moving = id;
        sizing = corner;
        start = new Rect(now[id]);
        good = new Rect(now[id]);
        from = save();
        over = false;
        lines.clear();
    }

    /** True while the screen being moved is over the other one. */
    public boolean isBad(int id) { return over && moving == id; }

    private static class Stop
    {
        final double to, line;
        Stop(double to, double line) { this.to = to; this.line = line; }
    }

    private Stop nearest(double v, double max, double... stops)
    {
        Stop best = null;
        double d = 6 * unit;
        for (int i = 0; i < stops.length; i += 2) {
            double e = Math.abs(v - stops[i]);
            if (stops[i] < -0.001 || stops[i] > max + 0.001 || e >= d)
                continue;
            d = e;
            best = new Stop(stops[i], stops[i + 1]);
        }
        return best;
    }

    /** Moves what was picked by so much from where it was, or near there when it snaps. */
    public void move(double dx, double dy)
    {
        lines.clear();
        Rect r = new Rect(start), o = now[1 - moving], h = home[moving];
        Stop sx = null, sy = null;
        if (sizing) {
            double max = Math.min(width - r.x, (height - r.y) / 0.75);
            r.w = Math.max(start.w + dx, (start.h() + dy) / 0.75);
            r.w = Math.max(Math.min(smallest(), max), Math.min(max, r.w));
            if (snap || guides)
                sx = nearest(r.w, max, o.w, r.x + o.w, h.w, r.x + h.w, max, r.x + max);
            if (snap && sx != null)
                r.w = sx.to;
        } else {
            r.x += dx;
            r.y += dy;
            inside(r);
            if (snap || guides) {
                sx = nearest(r.x, width - r.w,
                    (width - r.w) / 2, width / 2, 0, 0, width - r.w, width, o.x, o.x, o.right() - r.w, o.right(),
                    o.x + (o.w - r.w) / 2, o.x + o.w / 2, o.right(), o.right(), o.x - r.w, o.x, h.x, h.x);
                sy = nearest(r.y, height - r.h(),
                    0, 0, height - r.h(), height, o.y, o.y, o.bottom() - r.h(), o.bottom(),
                    o.y + (o.h() - r.h()) / 2, o.y + o.h() / 2, o.bottom(), o.bottom(), o.y - r.h(), o.y,
                    h.y, h.y, camera, camera);
            }
            if (snap && sx != null)
                r.x = sx.to;
            if (snap && sy != null)
                r.y = sy.to;
        }
        if (guides && sx != null)
            lines.add(new PadLayout.Line('v', sx.line, 0, 0, false));
        if (guides && sy != null)
            lines.add(new PadLayout.Line('h', sy.line, 0, 0, false));
        now[moving] = r;
        over = meet(r, o);
        if (!over)
            good = new Rect(r);
    }

    /** Ends the move. False when it was left over the other screen: it goes back to its last free place. */
    public boolean end()
    {
        lines.clear();
        boolean fine = !over;
        if (over)
            now[moving] = good;
        remember(from);
        moving = BOTH;
        over = false;
        return fine;
    }

    // ----------------------------------------------------------------- sizes

    /** Size of a screen (BOTH = the upper one's) in percent of the one the app gives it. */
    public int percent(int id)
    {
        int i = id == BOTH ? UPPER : id;
        return (int) round(now[i].w / home[i].w * 100);
    }

    /** Makes a screen (or both, as one picture) bigger or smaller by so many percent. */
    public int resize(int id, int by)
    {
        String was = save();
        int i = id == BOTH ? UPPER : id;
        double f = (percent(id) + by) / 100.0 * home[i].w / now[i].w;
        Rect a = now[i], b = id == BOTH ? now[TOUCH] : a;
        double left = Math.min(a.x, b.x), top = Math.min(a.y, b.y);
        double w = Math.max(a.right(), b.right()) - left, h = Math.max(a.bottom(), b.bottom()) - top;
        if (by < 0 && Math.min(a.w, b.w) * f < smallest() - 0.001)
            return TOO_SMALL;
        if (by > 0) {
            // The last step goes only as far as the phone.
            f = Math.min(f, Math.min(width / w, height / h));
            if (f < 1.002)
                return TOO_BIG;
        }
        double x = Math.max(0, Math.min(width - w * f, left + w / 2 - w * f / 2));
        double y = Math.max(0, Math.min(height - h * f, top + h / 2 - h * f / 2));
        for (int k = 0; k < 2; k++)
            if (id == BOTH || id == k)
                now[k] = inside(new Rect(x + (now[k].x - left) * f, y + (now[k].y - top) * f, now[k].w * f));
        if (meet(now[UPPER], now[TOUCH])) {
            load(was);
            return NO_ROOM;
        }
        remember(was);
        return DONE;
    }

    /** Each screen takes the place and the size of the other. */
    public void flip()
    {
        String was = save();
        Rect r = now[UPPER];
        now[UPPER] = now[TOUCH];
        now[TOUCH] = r;
        remember(was);
    }

    // -------------------------------------------------------- undo and reset

    private void remember(String was)
    {
        if (was.equals(save()))
            return;
        undo.addLast(was);
        if (undo.size() > 50)
            undo.removeFirst();
    }

    public boolean canUndo() { return !undo.isEmpty(); }

    public void undo()
    {
        if (!undo.isEmpty())
            load(undo.removeLast());
    }

    public void reset()
    {
        String was = save();
        toHome();
        remember(was);
    }
}
