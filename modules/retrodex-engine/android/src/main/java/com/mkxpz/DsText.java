package com.mkxpz;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.regex.Pattern;

/**
 * Reads the dialogue on the upper screen of a DS Pokemon game (fourth and fifth
 * generation and their hacks) from the console's memory, without addresses for
 * each game: while the words are being written, one pointer walks along them.
 * When the window closes is seen on the picture itself. Nothing is written.
 */
public final class DsText
{
    private static final int SIZE = 0x400000, MASK = SIZE - 1;
    /** The picture given to seen(): both screens, one over the other. */
    public static final int WIDE = 64, HIGH = 96;

    private final boolean mFifth;
    private byte[] s, mBefore;
    private boolean mFirst = true;
    private final Map<Integer, Integer> mStart = new HashMap<>();
    private int mPointer = -1, mBegin, mLast = -1, mQuiet = 0;
    private int[] mWindow;

    /** What is on the screen: null without a dialogue. The page is text[from, to). */
    public String text;
    public int from, to;
    public int top = 740, bottom = 1000;
    public boolean fight;

    private DsText(boolean fifth) { mFifth = fifth; s = new byte[SIZE]; mBefore = new byte[SIZE]; }

    /** From the game's code in the header; null for games that write in some other way. */
    public static DsText of(String code)
    {
        if (code != null && code.matches("(ADA|APA|CPU|IPK|IPG).*"))
            return new DsText(false);
        return code != null && code.matches("(IRB|IRA|IRE|IRD).*") ? new DsText(true) : null;
    }

    /** Where the next copy of the memory goes: then look(). */
    public byte[] room()
    {
        byte[] old = mBefore;
        mBefore = s;
        s = old;
        return s;
    }

    public void look()
    {
        mQuiet++;
        if (!mFirst)
            walk();
        mFirst = false;
    }

    private int u16(int at) { return s[at] & 255 | (s[at + 1] & 255) << 8; }

    private void walk()
    {
        int best = -1, far = -1;
        for (int i = 0; i < SIZE; i += 4) {
            // 0x02000000-0x023FFFFF, even.
            if (s[i + 3] != 2 || (s[i + 2] & 0xC0) != 0 || (s[i] & 1) != 0 || mBefore[i + 3] != 2)
                continue;
            int now = s[i] & 255 | (s[i + 1] & 255) << 8 | (s[i + 2] & 255) << 16;
            int was = mBefore[i] & 255 | (mBefore[i + 1] & 255) << 8 | (mBefore[i + 2] & 255) << 16;
            if (now == was || now - was > 48 || now - was < 2 || was < 4 || now > SIZE - 64 || !words(was, now))
                continue;
            // Of more than one, that with the longest words: the dialogue.
            int start = start(i, was), long_ = length(start);
            if (long_ > far) {
                far = long_;
                best = i;
                mBegin = start;
            }
        }
        if (best < 0) {
            // At the red arrow, or all written: the same words until the window closes.
            if (mPointer >= 0 && text != null)
                show(mBegin, value(mPointer));
            return;
        }
        mPointer = best;
        show(mBegin, value(best));
    }

    private int value(int at) { return (s[at] & 255 | (s[at + 1] & 255) << 8 | (s[at + 2] & 255) << 16) & MASK; }

    private void show(int start, int now)
    {
        if (now < start || now - start > 4000)
            return;
        Page page = read(start);
        if (page == null)
            return;
        int here = 0;
        while (here < page.at.size() && page.at.get(here) < now - start)
            here++;
        int a = 0, b = page.text.length();
        for (int q : page.starts) {
            if (q == 0 || q < here)
                a = q;
            else {
                b = q;
                break;
            }
        }
        // The space between two pages belongs to neither.
        while (b > a && page.text.charAt(b - 1) == ' ')
            b--;
        String shown = page.text.substring(a, b).trim();
        if (shown.indexOf(' ') < 0 || !shown.matches("(?s).*\\p{L}{2}.*"))
            return;
        if (!page.text.equals(text) || a != from) {
            mQuiet = 0;
            mWindow = null;
            if (BEGINS.matcher(shown).find())
                fight = true;
            else if (ENDS.matcher(shown).find())
                fight = false;
        }
        text = page.text;
        from = a;
        to = b;
    }

    static final Pattern BEGINS = Pattern.compile("^(?:A wild|Wild|The wild) .+ appeared|would like to battle|challenged? by|sent out|^Go! |used [^.!?]+!$");
    static final Pattern ENDS = Pattern.compile("^Got away safely|blacked out|whited out| got \\$|was defeated|^(?:You|Player) defeated");

    // ------------------------------------------------- is the window still there?

    /** A small picture of both screens (WIDE x HIGH, ARGB): asked only while there is a dialogue. */
    public void seen(int[] picture)
    {
        if (text == null || picture == null || picture.length < WIDE * HIGH)
            return;
        // The frame of the window and its empty sides: the same as long as it is open.
        if (mWindow == null && mQuiet >= 2) {
            // The fifth generation also speaks in a window at the top.
            int low = light(picture, 38), high = light(picture, 2);
            boolean up = high >= 14 && low < 10;
            top = up ? 0 : 740;
            bottom = up ? 260 : 1000;
        }
        int first = top == 0 ? 1 : 38;
        int[] now = new int[36];
        int n = 0;
        for (int y = first; y < first + 9; y += 4)
            for (int x : new int[] { 2, 3, 4, 52, 54, 56, 58, 60, 61 })
                now[n++] = picture[y * WIDE + x];
        for (int x = 6; x < 60; x += 6)
            now[n++] = picture[(first + 9) * WIDE + x];
        if (mWindow == null) {
            // Some looks later, when it has finished opening.
            if (mQuiet >= 2)
                mWindow = now;
            return;
        }
        int other = 0;
        for (int i = 0; i < n; i++)
            if (distance(now[i], mWindow[i]) > 90)
                other++;
        if (other > n * 0.45) {
            text = null;
            mPointer = -1;
            mWindow = null;
        }
    }

    private static int light(int[] picture, int first)
    {
        int n = 0;
        for (int y = first; y < first + 8; y += 3)
            for (int x = 6; x < 60; x += 9) {
                int c = picture[y * WIDE + x];
                if (Math.min(c >> 16 & 255, Math.min(c >> 8 & 255, c & 255)) > 200)
                    n++;
            }
        return n;
    }

    private static int distance(int a, int b)
    {
        return Math.abs((a >> 16 & 255) - (b >> 16 & 255)) + Math.abs((a >> 8 & 255) - (b >> 8 & 255)) + Math.abs((a & 255) - (b & 255));
    }

    // ------------------------------------------------- the letters

    private boolean good(int c)
    {
        return mFifth ? c >= 0x20 && c < 0x180 || c == 0xFFFE || c == 0xF000 || c >= 0x2010 && c < 0x2030 || c >= 0x246D && c < 0x2490
            : c >= 0x121 && c < 0x1F0 || c == 0xE000 || c == 0x25BC || c == 0x25BD || c == 0xFFFE;
    }

    /** What may stand in a control code: its kind, how many numbers, the numbers. */
    private static boolean code(int c) { return c < 0x20 || c >= 0xBD00 && c < 0xC000 || c >= 0xFF00 && c < 0xFF10 || c >= 0x200 && c < 0x210; }

    private boolean words(int a, int b)
    {
        int letters = 0;
        for (int i = a; i < b; i += 2) {
            int c = u16(i);
            if (good(c))
                letters++;
            else if (!code(c))
                return false;
        }
        return letters > 0 && (good(u16(b)) || u16(b) == 0xFFFF || code(u16(b)));
    }

    private int start(int pointer, int was)
    {
        Integer known = mStart.get(pointer);
        if (known != null && known <= was && was - known < 4000 && read(known) != null && !ended(known, was))
            return known;
        int a = was;
        while (a > 2 && was - a < 2400 && (good(u16(a - 2)) || a > 8 && code(u16(a - 2)) && (good(u16(a - 4)) || code(u16(a - 4))) && inCode(a - 2)))
            a -= 2;
        if (mStart.size() > 200)
            mStart.clear();
        mStart.put(pointer, a);
        return a;
    }

    /** One of the numbers after the mark of a control code. */
    private boolean inCode(int at)
    {
        for (int i = 1; i <= 4; i++)
            if (u16(at - 2 * i) == (mFifth ? 0xF000 : 0xFFFE))
                return true;
        return false;
    }

    private boolean ended(int a, int b)
    {
        for (int i = a; i < b; i += 2)
            if (u16(i) == 0xFFFF)
                return true;
        return false;
    }

    private int length(int start)
    {
        int n = 0;
        while (n < 1200 && start + 2 * n < SIZE - 2 && u16(start + 2 * n) != 0xFFFF)
            n++;
        return n;
    }

    private static final class Page
    {
        String text;
        final List<Integer> at = new ArrayList<>(), starts = new ArrayList<>();
    }

    private static final String SIGNS = "!?,.…·/‘’“”„«»()♂♀+-*#=&~:;";

    private String letter(int c)
    {
        if (mFifth)
            return c == 0x246D ? "♂" : c == 0x246E ? "♀" : c == 0x2486 ? "PK" : c == 0x2487 ? "MN" : c == 0x2019 ? "'" : c >= 0x246D && c < 0x2490 ? "" : "" + (char) c;
        if (c < 0x12B) return "" + (char) ('0' + c - 0x121);
        if (c < 0x145) return "" + (char) ('A' + c - 0x12B);
        if (c < 0x15F) return "" + (char) ('a' + c - 0x145);
        // À to ÿ in the order of the usual table, without × and ÷.
        if (c < 0x19F) return "" + (char) (0xC0 + c - 0x15F);
        if (c == 0x1B3) return "'";
        if (c >= 0x1AB && c < 0x1AB + SIGNS.length()) return "" + SIGNS.charAt(c - 0x1AB);
        return c == 0x1D2 ? "%" : c == 0x1DE ? " " : c == 0x1E0 ? "PK" : c == 0x1E1 ? "MN" : c == 0x1A8 ? "$" : "";
    }

    private Page read(int start)
    {
        Page page = new Page();
        StringBuilder out = new StringBuilder();
        page.starts.add(0);
        for (int i = 0; i < 1600 && start + 2 * i < SIZE - 8; i++) {
            int c = u16(start + 2 * i);
            if (c == 0xFFFF) {
                page.text = GbaText.quiet(out.toString());
                return page;
            }
            String add;
            boolean fresh = false;
            if (c == (mFifth ? 0xF000 : 0xFFFE)) {
                int kind = u16(start + 2 * i + 2), more = u16(start + 2 * i + 4);
                if (more > 8)
                    return null;
                i += 2 + more;
                fresh = mFifth && kind == 0xBE01;
                add = mFifth && kind == 0xBE00 ? " " : "";
            } else if (!mFifth && (c == 0x25BC || c == 0x25BD)) {
                fresh = c == 0x25BC;
                add = " ";
            } else if (c == (mFifth ? 0xFFFE : 0xE000))
                add = " ";
            else if (!good(c))
                return null;
            else
                add = letter(c);
            if (add.equals(" ") && out.length() > 0 && out.charAt(out.length() - 1) == ' ')
                add = "";
            for (int k = 0; k < add.length(); k++)
                page.at.add(2 * i);
            out.append(add);
            if (fresh)
                page.starts.add(out.length());
        }
        return null;
    }
}
