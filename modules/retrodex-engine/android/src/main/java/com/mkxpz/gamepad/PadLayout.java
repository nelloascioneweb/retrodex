package com.mkxpz.gamepad;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Deque;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Where the on-screen buttons are, and the rules to move them: snapping and
 * guide lines, mirrored sides, sizes, no button over another one, undo.
 *
 * <p>No Android classes: the test runs it on a computer. The iPhone has the
 * same rules in ios/RetrodexPadLayout.h, and modules/retrodex-engine/test/pad
 * checks that both give the same answers. Change them together.</p>
 *
 * <p>Only the buttons the player changed are saved, as a distance from the
 * nearest edges in units of the layout: every other button stays where the
 * app puts it, also on another screen size or in a later version.</p>
 */
public class PadLayout
{
    public static final String DPAD = "+";
    public static final String SWAP = "SWAP";
    public static final String SPEED = "SPEED";
    /** GBA and DS: the quick state, saved by one and loaded by the other. */
    public static final String SAVE = "SAVE", LOAD = "LOAD";
    /**
     * Stands for the menu button in the answers of {@link #end} and {@link #resize}.
     * In a GBA or DS game it is a button like the others, with this name.
     */
    public static final String MENU = "MENU";
    public static final int MIN_SIZE = 60, MAX_SIZE = 180;

    private static final String[] FACE = { "A", "B", "X", "Y" };

    public static class Key
    {
        public final String id;
        public final boolean round;
        final double homeX, homeY, homeW, homeH;
        /** Centre and size, in pixels. */
        public double x, y, w, h;
        /** Size in percent. */
        public int size = 100;

        Key(String id, double x, double y, double w, double h, boolean round)
        {
            this.id = id;
            this.round = round;
            homeX = this.x = x + w / 2;
            homeY = this.y = y + h / 2;
            homeW = this.w = w;
            homeH = this.h = h;
        }

        void resize(int percent)
        {
            size = percent;
            w = homeW * percent / 100;
            h = homeH * percent / 100;
        }
    }

    /** A guide line: 'v' at x = a, 'h' at y = a, 'd' from a to b at height c. */
    public static class Line
    {
        public final char type;
        public final double a, b, c;
        /** Where the app puts the button, or the middle of the screen: drawn dashed. */
        public final boolean dashed;

        Line(char type, double a, double b, double c, boolean dashed)
        {
            this.type = type;
            this.a = a;
            this.b = b;
            this.c = c;
            this.dashed = dashed;
        }
    }

    public static class Box
    {
        public double left = 1e9, top = 1e9, right = -1e9, bottom = -1e9;
        public double x() { return (left + right) / 2; }
        public double y() { return (top + bottom) / 2; }
        public double w() { return right - left; }
        public double h() { return bottom - top; }
    }

    public final double width, height, unit;
    public final List<Key> keys = new ArrayList<>();
    public final List<Line> lines = new ArrayList<>();
    /** The player's choices. */
    public boolean guides = true, snap = true, mirror = false, group = true;

    private double[] menu; // left, top, right, bottom
    private final Deque<String> undo = new ArrayDeque<>();

    // The button being moved.
    private List<String> moving, twin;
    private List<String> before;
    private Box start;
    private Map<String, double[]> good;
    private String over;
    private String from;

    public PadLayout(double width, double height, double unit)
    {
        this.width = width;
        this.height = height;
        this.unit = unit;
    }

    /** A button where the app puts it (left, top, width, height). */
    public void add(String id, double x, double y, double w, double h, boolean round)
    {
        keys.add(new Key(id, x, y, w, h, round));
    }

    /** The menu button, which stays where it is: nothing may cover it. */
    public void setMenu(double x, double y, double w, double h)
    {
        menu = new double[] { x, y, x + w, y + h };
    }

    public Key key(String id)
    {
        for (Key k : keys)
            if (k.id.equals(id))
                return k;
        return null;
    }

    // ------------------------------------------------------------ saved text

    private static long round(double v) { return (long) Math.floor(v + 0.5); }

    private String entry(Key k)
    {
        boolean r = k.x > width / 2, b = k.y > height / 2;
        return k.id + ":" + (r ? 1 : 0) + ":" + (b ? 1 : 0)
            + ":" + round((r ? width - k.x : k.x) / unit * 100)
            + ":" + round((b ? height - k.y : k.y) / unit * 100)
            + ":" + k.size;
    }

    private boolean isHome(Key k)
    {
        return k.size == 100 && Math.abs(k.x - k.homeX) < 0.02 * unit && Math.abs(k.y - k.homeY) < 0.02 * unit;
    }

    /** True when these buttons (null = all) are where the app puts them. */
    public boolean isHome(List<String> ids)
    {
        for (Key k : keys)
            if ((ids == null || ids.contains(k.id)) && !isHome(k))
                return false;
        return true;
    }

    /** What to keep: empty when nothing is changed. */
    public String save()
    {
        StringBuilder s = new StringBuilder();
        for (Key k : keys)
            if (!isHome(k))
                s.append(s.length() > 0 ? ";" : "").append(entry(k));
        return s.toString();
    }

    /** Puts the buttons as saved; what cannot be read stays where the app puts it. */
    public void load(String text)
    {
        for (Key k : keys)
            toHome(k);
        if (text == null)
            return;
        for (String part : text.trim().split(";")) {
            String[] f = part.split(":");
            Key k = f.length == 6 ? key(f[0]) : null;
            if (k == null)
                continue;
            try {
                long dx = number(f[3]), dy = number(f[4]);
                int size = (int) number(f[5]);
                if (size < MIN_SIZE || size > MAX_SIZE)
                    continue;
                k.resize(size);
                k.x = f[1].equals("1") ? width - dx * unit / 100 : dx * unit / 100;
                k.y = f[2].equals("1") ? height - dy * unit / 100 : dy * unit / 100;
                k.x = inside(k.x, k.w / 2, width);
                k.y = inside(k.y, k.h / 2, height);
            } catch (NumberFormatException e) {
                toHome(k);
            }
        }
    }

    private static long number(String s)
    {
        if (s.length() > 9)
            throw new NumberFormatException(s);
        return Long.parseLong(s);
    }

    private void toHome(Key k)
    {
        k.resize(100);
        k.x = k.homeX;
        k.y = k.homeY;
    }

    private double inside(double v, double half, double max)
    {
        double m = half + 3 * unit;
        return Math.max(m, Math.min(max - m, v));
    }

    // ---------------------------------------------------------------- groups

    /** The buttons that move with this one: A B X Y together, unless the player parts them. */
    public List<String> groupOf(String id)
    {
        List<String> g = face();
        return group && g.contains(id) ? g : Collections.singletonList(id);
    }

    private List<String> face()
    {
        List<String> g = new ArrayList<>();
        for (String f : FACE)
            if (key(f) != null)
                g.add(f);
        return g;
    }

    /** The buttons at the other side: d-pad and A B X Y, L and R, SELECT and START, the two of the quick state. */
    public List<String> twinOf(List<String> ids)
    {
        String id = ids.get(0), t = null;
        if (id.equals("L")) t = "R";
        else if (id.equals("R")) t = "L";
        else if (id.equals("SELECT")) t = "START";
        else if (id.equals("START")) t = "SELECT";
        else if (id.equals(SAVE)) t = LOAD;
        else if (id.equals(LOAD)) t = SAVE;
        else if (id.equals(DPAD)) return face();
        else if (ids.size() > 1) t = DPAD;
        return t == null || key(t) == null ? null : Collections.singletonList(t);
    }

    public Box box(List<String> ids)
    {
        Box b = new Box();
        for (Key k : keys) {
            if (!ids.contains(k.id))
                continue;
            b.left = Math.min(b.left, k.x - k.w / 2);
            b.right = Math.max(b.right, k.x + k.w / 2);
            b.top = Math.min(b.top, k.y - k.h / 2);
            b.bottom = Math.max(b.bottom, k.y + k.h / 2);
        }
        return b;
    }

    /** The button at this point, or the nearest one within reach; null if none. */
    public String pick(double x, double y)
    {
        Key best = null;
        double d = 12 * unit;
        for (Key k : keys) {
            double dx = Math.max(0, Math.abs(x - k.x) - k.w / 2), dy = Math.max(0, Math.abs(y - k.y) - k.h / 2);
            double e = Math.sqrt(dx * dx + dy * dy);
            if (e < d || (best != null && e == d && k.w < best.w)) {
                d = e;
                best = k;
            }
        }
        return best == null ? null : best.id;
    }

    private void shift(List<String> ids, double dx, double dy)
    {
        for (Key k : keys)
            if (ids.contains(k.id)) {
                k.x += dx;
                k.y += dy;
            }
    }

    // -------------------------------------------------------------- overlaps

    private static boolean over(Key a, Key b, double unit)
    {
        double dx = Math.abs(a.x - b.x), dy = Math.abs(a.y - b.y);
        if (a.round && b.round)
            return Math.sqrt(dx * dx + dy * dy) < (a.w + b.w) / 2 - 2 * unit;
        // The d-pad is a cross: its corners are free.
        if (a.id.equals(DPAD) || b.id.equals(DPAD)) {
            Key pad = a.id.equals(DPAD) ? a : b, k = pad == a ? b : a;
            return touch(dx, dy, pad.w, pad.h / 3, k, unit) || touch(dx, dy, pad.w / 3, pad.h, k, unit);
        }
        return touch(dx, dy, a.w, a.h, b, unit);
    }

    private static boolean touch(double dx, double dy, double w, double h, Key k, double unit)
    {
        return dx < (w + k.w) / 2 - unit && dy < (h + k.h) / 2 - unit;
    }

    /** Every pair of buttons one over the other, as "id|id". */
    public List<String> clashes()
    {
        List<String> all = new ArrayList<>();
        for (int i = 0; i < keys.size(); i++) {
            Key a = keys.get(i);
            if (menu != null && a.x + a.w / 2 > menu[0] && a.x - a.w / 2 < menu[2] && a.y + a.h / 2 > menu[1] && a.y - a.h / 2 < menu[3])
                all.add(a.id + "|" + MENU);
            for (int j = i + 1; j < keys.size(); j++)
                if (over(a, keys.get(j), unit))
                    all.add(a.id + "|" + keys.get(j).id);
        }
        return all;
    }

    /** The first overlap that was not already there. */
    private String newClash(List<String> had)
    {
        for (String c : clashes())
            if (!had.contains(c))
                return c;
        return null;
    }

    // ---------------------------------------------------------------- moving

    /** Starts moving a button with its group; answers what moves. */
    public List<String> begin(String id)
    {
        moving = groupOf(id);
        twin = mirror ? twinOf(moving) : null;
        start = box(moving);
        before = clashes();
        from = save();
        good = places();
        over = null;
        lines.clear();
        return moving;
    }

    public Box startBox() { return start; }

    /** True while what moves (or its twin) is over another button. */
    public boolean isBad(String id)
    {
        return over != null && moving != null && (moving.contains(id) || (twin != null && twin.contains(id)));
    }

    private Map<String, double[]> places()
    {
        Map<String, double[]> p = new LinkedHashMap<>();
        for (Key k : keys)
            p.put(k.id, new double[] { k.x, k.y });
        return p;
    }

    private static class Stop
    {
        final double at, offset, near;
        final char kind; // 'm' mirrored, 'a' aligned, 'c' middle, 'o' where the app puts it
        final Box box;

        Stop(double at, double offset, char kind, Box box, double near)
        {
            this.at = at;
            this.offset = offset;
            this.kind = kind;
            this.box = box;
            this.near = near;
        }
    }

    private Stop nearest(double v, List<Stop> stops, double half, double max)
    {
        Stop best = null;
        double d = 6 * unit;
        for (Stop s : stops) {
            double to = s.at - s.offset;
            if (Math.abs(inside(to, half, max) - to) > 0.001)
                continue; // not reachable
            double e = Math.abs(v - to);
            // The other side counts a little more than the rest.
            if (e < 6 * unit && e - s.near < d - 0.25 * unit) {
                d = e - s.near;
                best = s;
            }
        }
        return best;
    }

    /** Moves the centre of what was picked here, or near here when it snaps. */
    public void move(double x, double y)
    {
        lines.clear();
        double hw = start.w() / 2, hh = start.h() / 2;
        x = inside(x, hw, width);
        y = inside(y, hh, height);
        if (guides || snap) {
            List<Stop> xs = new ArrayList<>(), ys = new ArrayList<>();
            List<String> other = twinOf(moving);
            if (twin == null && other != null) {
                Box b = box(other);
                xs.add(new Stop(width - b.x(), 0, 'm', b, 3 * unit));
                ys.add(new Stop(b.y(), 0, 'a', b, 3 * unit));
            }
            List<String> done = new ArrayList<>(moving);
            if (twin != null)
                done.addAll(twin);
            for (Key k : keys) {
                if (done.contains(k.id))
                    continue;
                List<String> g = groupOf(k.id);
                done.addAll(g);
                Box b = box(g);
                xs.add(new Stop(b.x(), 0, 'a', b, 0));
                xs.add(new Stop(b.left, -hw, 'a', b, 0));
                xs.add(new Stop(b.right, hw, 'a', b, 0));
                ys.add(new Stop(b.y(), 0, 'a', b, 0));
                ys.add(new Stop(b.top, -hh, 'a', b, 0));
                ys.add(new Stop(b.bottom, hh, 'a', b, 0));
            }
            Box home = new Box();
            for (Key k : keys)
                if (moving.contains(k.id)) {
                    home.left = Math.min(home.left, k.homeX - k.homeW / 2);
                    home.right = Math.max(home.right, k.homeX + k.homeW / 2);
                    home.top = Math.min(home.top, k.homeY - k.homeH / 2);
                    home.bottom = Math.max(home.bottom, k.homeY + k.homeH / 2);
                }
            xs.add(new Stop(width / 2, 0, 'c', null, 0));
            xs.add(new Stop(home.x(), 0, 'o', null, 0));
            ys.add(new Stop(home.y(), 0, 'o', null, 0));
            Stop sx = nearest(x, xs, hw, width), sy = nearest(y, ys, hh, height);
            if (snap) {
                if (sx != null) x = sx.at - sx.offset;
                if (sy != null) y = sy.at - sy.offset;
            }
            if (guides) {
                if (sx != null && sx.kind == 'm') {
                    // The same distance from the two sides.
                    lines.add(new Line('v', width / 2, 0, 0, true));
                    lines.add(distance(sx.box.left, sx.box.right, sx.box.y()));
                    lines.add(distance(x - hw, x + hw, y));
                } else if (sx != null) {
                    lines.add(new Line('v', sx.at, 0, 0, sx.kind == 'o'));
                }
                if (sy != null)
                    lines.add(new Line('h', sy.at, 0, 0, sy.kind == 'o'));
            }
        }
        Box b = box(moving);
        shift(moving, x - b.x(), y - b.y());
        if (twin != null) {
            Box t = box(twin);
            shift(twin, inside(width - x, t.w() / 2, width) - t.x(), inside(y, t.h() / 2, height) - t.y());
            if (guides)
                lines.add(new Line('v', width / 2, 0, 0, true));
        }
        over = newClash(before);
        if (over == null)
            good = places();
    }

    private Line distance(double left, double right, double y)
    {
        return (left + right) / 2 < width / 2 ? new Line('d', 0, left, y, false) : new Line('d', width, right, y, false);
    }

    /**
     * Ends the move. A button left over another one goes back to its last free
     * place: answers that pair ("id|id"), else null.
     */
    public String end()
    {
        lines.clear();
        String clash = over;
        if (clash != null)
            for (Key k : keys) {
                double[] p = good.get(k.id);
                k.x = p[0];
                k.y = p[1];
            }
        remember(from);
        moving = twin = null;
        over = null;
        return clash;
    }

    // ----------------------------------------------------------------- sizes

    /**
     * Makes these buttons (null = all) bigger or smaller by so many percent.
     * All together, neighbours that would touch slide apart a little.
     * Answers the pair with no room between ("id|id"; nothing changes), else null.
     */
    public String resize(List<String> ids, int percent)
    {
        String was = save();
        List<String> had = clashes();
        List<List<String>> list = new ArrayList<>();
        if (ids != null) {
            list.add(ids);
            if (mirror && twinOf(ids) != null)
                list.add(twinOf(ids));
        } else {
            List<String> done = new ArrayList<>();
            for (Key k : keys)
                if (!done.contains(k.id)) {
                    list.add(groupOf(k.id));
                    done.addAll(groupOf(k.id));
                }
        }
        for (List<String> g : list) {
            Box b = box(g);
            for (Key k : keys)
                if (g.contains(k.id)) {
                    int size = Math.max(MIN_SIZE, Math.min(MAX_SIZE, k.size + percent));
                    double f = (double) size / k.size;
                    k.resize(size);
                    k.x = b.x() + (k.x - b.x()) * f;
                    k.y = b.y() + (k.y - b.y()) * f;
                }
            push(g, 0, 0);
            // Buttons parted before and joined again can be wider than the screen.
            for (Key k : keys)
                if (g.contains(k.id)) {
                    k.x = inside(k.x, k.w / 2, width);
                    k.y = inside(k.y, k.h / 2, height);
                }
        }
        String clash = newClash(had);
        for (int i = 0; ids == null && clash != null && i < 120; i++) {
            apart(clash);
            clash = newClash(had);
        }
        if (clash != null) {
            load(was);
            return clash;
        }
        remember(was);
        return null;
    }

    private void apart(String pair)
    {
        String[] id = pair.split("\\|");
        Key a = key(id[0]), b = key(id[1]);
        double bx = b != null ? b.x : (menu[0] + menu[2]) / 2, by = b != null ? b.y : (menu[1] + menu[3]) / 2;
        double bw = b != null ? b.w : menu[2] - menu[0], bh = b != null ? b.h : menu[3] - menu[1];
        double ox = (a.w + bw) / 2 - Math.abs(a.x - bx), oy = (a.h + bh) / 2 - Math.abs(a.y - by);
        double dx = ox < oy ? (a.x < bx ? -unit : unit) : 0, dy = ox < oy ? 0 : (a.y < by ? -unit : unit);
        push(groupOf(a.id), dx, dy);
        if (b != null)
            push(groupOf(b.id), -dx, -dy);
    }

    /** Moves a group, inside the screen. */
    private void push(List<String> g, double dx, double dy)
    {
        Box b = box(g);
        shift(g, inside(b.x() + dx, b.w() / 2, width) - b.x(), inside(b.y() + dy, b.h() / 2, height) - b.y());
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

    /**
     * Puts these buttons (null = all) back where the app puts them. False when
     * another button is there now (nothing changes).
     */
    public boolean reset(List<String> ids)
    {
        String was = save();
        List<String> had = clashes();
        for (Key k : keys)
            if (ids == null || ids.contains(k.id))
                toHome(k);
        if (ids != null && newClash(had) != null) {
            load(was);
            return false;
        }
        remember(was);
        return true;
    }
}
