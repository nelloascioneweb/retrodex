package com.mkxpz;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Reads the dialogue on the screen of a GBA Pokemon game (third generation and
 * its hacks) from a saved state of mGBA, without addresses for each game: the
 * games write their words with "text printers", found here by their shape, and
 * show them in windows whose tiles are numbered one after the other.
 * Nothing is written into the game.
 */
public final class GbaText
{
    // Where mGBA's state keeps the console's memory.
    private static final int VRAM = 0x1000, IWRAM = 0x19000, EWRAM = 0x21000, EWRAM_SIZE = 0x40000, STATE = 0x61000;
    private static final int PRINTER = 0x24;

    private final byte[] mRom;
    private byte[] s;
    private final boolean mRuby;
    private byte[] mBefore;

    private int mTable = -1, mTurn = 0;
    private final Map<Integer, Integer> mVotes = new HashMap<>(), mSeen = new HashMap<>(), mStart = new HashMap<>();
    private final Set<Integer> mBuffers = new HashSet<>();
    private int mQuiet = 0;
    private boolean mBoxed, mIdle = true;

    /** What is on the screen: null without a dialogue. The page is text[from, to). */
    public String text;
    public int from, to, top = 740, bottom = 1000;
    public boolean fight;

    public GbaText(byte[] rom)
    {
        mRom = rom;
        // Ruby and Sapphire, the first two, write in a way of their own.
        mRuby = rom.length > 0xB0 && rom[0xAC] == 'A' && rom[0xAD] == 'X' && (rom[0xAE] == 'V' || rom[0xAE] == 'P');
    }

    /** The names of the creatures, from the list every game has. */
    public List<String> names()
    {
        List<String> out = new ArrayList<>();
        for (String first : new String[] { "BULBASAUR", "Bulbasaur" }) {
            byte[] a = code(first), b = code(first.equals("BULBASAUR") ? "IVYSAUR" : "Ivysaur");
            for (int i = 0; i < mRom.length - 30; i++) {
                if (mRom[i] != a[0] || mRom[i + 1] != a[1] || !is(a, i))
                    continue;
                for (int step = 11; step < 600; step += step < 20 ? 1 : 4) {
                    if (!is(b, i + step))
                        continue;
                    for (int k = 0, at = i; k < 1500 && at + step < mRom.length; k++, at += step) {
                        Page p = read(0x08000000 + at);
                        if (p == null || p.text.length() >= step)
                            break;
                        if (p.text.length() > 2 && Character.isUpperCase(p.text.charAt(0)))
                            out.add(p.text.charAt(0) + p.text.substring(1).toLowerCase(java.util.Locale.ROOT));
                    }
                    return out;
                }
            }
        }
        return out;
    }

    private boolean is(byte[] a, int at)
    {
        for (int i = 0; i < a.length; i++)
            if (at + i >= mRom.length || mRom[at + i] != a[i])
                return false;
        return true;
    }

    private static byte[] code(String word)
    {
        byte[] out = new byte[word.length() + 1];
        for (int i = 0; i < word.length(); i++)
            out[i] = (byte) (word.charAt(i) < 'a' ? 0xBB + word.charAt(i) - 'A' : 0xD5 + word.charAt(i) - 'a');
        out[word.length()] = (byte) 0xFF;
        return out;
    }

    /** One look, some ten times a second. */
    public void look(byte[] state)
    {
        if (state == null || state.length < STATE)
            return;
        s = state;
        if (!mRuby && mTurn++ % (mIdle ? 2 : 30) == 0)
            find();
        int[] box = box();
        boolean printing = mRuby ? ruby(box) : mTable >= 0 && printers(box);
        mIdle = !printing;
        if (printing) {
            mQuiet = 0;
            mBoxed = box != null;
        } else if (text != null) {
            mQuiet++;
            // All written: it stays as long as its window; where no window is seen, for a while.
            mBoxed |= box != null;
            if (mBoxed ? box == null && mQuiet > (fight ? 15 : 1) : mQuiet > 25)
                text = null;
        }
        if (box != null) {
            top = Math.max(0, (box[1] - 1) * 50);
            bottom = Math.min(1000, (box[1] + box[3] + 1) * 50);
            fight = !mRuby && box[4] < 28;
        }
    }

    // ------------------------------------------------- the printers

    private int u16(int at) { return s[at] & 255 | (s[at + 1] & 255) << 8; }
    private int u32(int at) { return u16(at) | u16(at + 2) << 16; }

    /** One byte of the console's memory, -1 outside. */
    private int at(int address)
    {
        int page = address >>> 24, low = address & 0xFFFFFF;
        if (page == 2)
            return low < EWRAM_SIZE ? s[EWRAM + low] & 255 : -1;
        int rom = address - 0x08000000;
        return page >= 8 && page < 10 && rom < mRom.length ? mRom[rom] & 255 : -1;
    }

    private boolean printer(int p)
    {
        if (s[p + 0x1B] != 1)
            return false;
        int page = s[p + 3] & 255, call = u32(p + 0x10);
        return (page == 2 || page == 8 || page == 9) && (s[p + 4] & 255) < 32 && (s[p + 5] & 255) < 13
            && (s[p + 0x1C] & 255) < 9 && (s[p + 0x1D] & 255) < 33 && (call == 0 || call >>> 25 == 4);
    }

    /** The table of the printers: where pointers to words move on, one letter after the other. */
    private void find()
    {
        int moving = -1;
        for (int p = EWRAM; p < EWRAM + EWRAM_SIZE - PRINTER; p += 4) {
            if (!printer(p))
                continue;
            int words = u32(p), table = p - (s[p + 4] & 255) * PRINTER;
            Page page = read(words);
            if (page == null || page.text.length() < 2 || table < EWRAM)
                continue;
            Integer before = mSeen.put(p, words);
            // A few letters on: the copy the game prepares before each text jumps instead.
            if (before != null && words > before && words - before < 60 && !ended(before, words)) {
                mVotes.merge(table, 1, Integer::sum);
                mStart.putIfAbsent(p, start(before));
                moving = table;
            }
        }
        // A text written whole at once passes through a printer of its own, which
        // is not in the table: when ours does nothing, the one at work is right.
        if (mIdle && moving >= 0) {
            mTable = moving;
            return;
        }
        int best = 0;
        for (Map.Entry<Integer, Integer> v : mVotes.entrySet())
            if (v.getValue() > best) {
                best = v.getValue();
                mTable = v.getKey();
            }
    }

    private boolean printers(int[] box)
    {
        boolean any = false;
        for (int w = 0; w < 32; w++) {
            int p = mTable + w * PRINTER;
            if (p + PRINTER > EWRAM + EWRAM_SIZE)
                break;
            if (!printer(p) || (s[p + 4] & 255) != w)
                continue;
            int now = u32(p);
            Integer start = mStart.get(p);
            if (start == null || now < start || now - start > 1500 || ended(start, now)) {
                start = start(now);
                mStart.put(p, start);
            }
            Page page = read(start);
            if (any || page == null)
                continue;
            any = show(page, now - start, box);
        }
        return any;
    }

    /** The page being written, "done" bytes of it; false when it is not a dialogue. */
    private boolean show(Page page, int done, int[] box)
    {
        int here = 0;
        while (here < page.at.size() && page.at.get(here) < done)
            here++;
        int a = 0, b = page.text.length();
        for (int q : page.starts) {
            // At the red arrow the pointer is on the next page, which is not written yet.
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
        // A list, a number, one word of a menu: not a dialogue.
        if (box == null && shown.indexOf(' ') < 0 || !shown.matches("(?s).*\\p{L}{2}.*"))
            return false;
        if (mRuby)
            fight = DsText.BEGINS.matcher(shown).find() || fight && !DsText.ENDS.matcher(shown).find() && box == null;
        text = page.text;
        from = a;
        to = b;
        return true;
    }

    // Ruby and Sapphire: in each window, how many letters are written and, right after, where the words are.
    private boolean ruby(int[] box)
    {
        byte[] was = mBefore;
        mBefore = s.clone();
        if (was == null || was.length != s.length)
            return false;
        int best = -1, most = 0;
        for (int p = IWRAM; p < EWRAM + EWRAM_SIZE - 4; p += 4) {
            int page = s[p + 3] & 255;
            if (page != 2 && page != 8 || p < EWRAM && p >= IWRAM + 0x8000)
                continue;
            int now = u16(p - 2), old = was[p - 2] & 255 | (was[p - 1] & 255) << 8;
            if (now <= old || now - old > 90 || now > 1200 || s[p] != was[p] || s[p + 1] != was[p + 1] || s[p + 2] != was[p + 2])
                continue;
            int words = u32(p);
            Page text = read(words);
            if (text == null || text.text.length() < 4 || ended(words, words + now - 1))
                continue;
            if (now > most) {
                most = now;
                best = p;
            }
        }
        if (best < 0)
            return false;
        int words = u32(best);
        Page page = read(words);
        return page != null && show(page, most, box);
    }

    private boolean ended(int a, int b)
    {
        for (int i = a; i < b; i++)
            if (at(i) == 0xFF)
                return true;
        return false;
    }

    /** First seen some letters late: back to where the words begin. */
    private int start(int now)
    {
        int start = back(now);
        if (start == now) {
            int near = -1;
            for (int b : mBuffers)
                if (b <= now && now - b <= 16)
                    near = Math.max(near, b);
            if (near >= 0)
                return near;
            while (now - start < 12 && letter(at(start - 1)))
                start--;
        }
        if (start >>> 24 == 2)
            mBuffers.add(start);
        return start;
    }

    /** Back over the words to the end of the text before, or to the empty memory before a buffer; "now" when there is none. */
    private int back(int now)
    {
        for (int i = 1; i <= 600; i++) {
            int c = at(now - i), before = at(now - i - 1);
            if (c == 0xFF || c == 0 && before == 0 && now >>> 24 == 2)
                return now - i + 1;
            // Not a letter: only after the sign of a colour, a pause or a name.
            if (c < 0 || LETTERS[c] == null && c < 0xFA && before != 0xFC && before != 0xFD && at(now - i - 2) != 0xFC)
                break;
        }
        return now;
    }

    private static boolean letter(int c) { return c >= 0xBB && c <= 0xEE || c == 0x1B; }

    // ------------------------------------------------- the letters

    private static final class Page
    {
        String text;
        final List<Integer> at = new ArrayList<>(), starts = new ArrayList<>();
    }

    private static final String[] LETTERS = new String[256];
    private static final int[] MORE = new int[32];
    static {
        LETTERS[0] = " ";
        for (int i = 0; i < 10; i++) LETTERS[0xA1 + i] = "" + i;
        for (int i = 0; i < 26; i++) {
            LETTERS[0xBB + i] = "" + (char) ('A' + i);
            LETTERS[0xD5 + i] = "" + (char) ('a' + i);
        }
        int[] codes = { 0x1B, 0xAB, 0xAC, 0xAD, 0xAE, 0xB0, 0xB1, 0xB2, 0xB3, 0xB4, 0xB5, 0xB6, 0xB7, 0xB8, 0xB9, 0xBA, 0xF0, 0x2D, 0x2E, 0x5B, 0x5C, 0x5D, 0x35, 0x36, 0x53, 0x54 };
        String[] signs = { "é", "!", "?", ".", "-", "…", "“", "”", "‘", "'", "♂", "♀", "$", ",", "×", "/", ":", "&", "+", "%", "(", ")", "=", ";", "PK", "MN" };
        for (int i = 0; i < codes.length; i++) LETTERS[codes[i]] = signs[i];
        // The European games: the accents, in the same places in all of them.
        int[] far = { 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x19, 0x1A, 0x1C, 0x1D, 0x1E, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2A, 0x2B, 0x51, 0x52, 0x5A, 0x68, 0x6F };
        String accents = "ÀÁÂÇÈÉÊËÌÎÏÒÓÔŒÙÚÛÑßàáçèêëìîïòóôœùúûñºª¿¡Íâí";
        for (int i = 0; i < far.length; i++) LETTERS[far[i]] = accents.substring(i, i + 1);
        // Colours, pauses, sounds: how many bytes follow each code.
        int[][] more = { { 1, 1 }, { 2, 1 }, { 3, 1 }, { 4, 3 }, { 5, 1 }, { 6, 1 }, { 8, 1 }, { 11, 2 }, { 12, 1 }, { 13, 1 }, { 14, 1 }, { 16, 2 }, { 17, 1 }, { 18, 1 }, { 19, 1 }, { 20, 1 } };
        for (int[] m : more) MORE[m[0]] = m[1];
    }

    /** The words at an address, up to their end; null when they are not words. */
    private Page read(int address)
    {
        Page page = new Page();
        StringBuilder out = new StringBuilder();
        page.starts.add(0);
        for (int i = 0; i < 1200; i++) {
            int c = at(address + i);
            if (c < 0)
                return null;
            if (c == 0xFF) {
                page.text = quiet(out.toString());
                return page;
            }
            if (c == 0xFC) {
                int code = at(address + i + 1);
                i += 1 + (code >= 0 && code < 32 ? MORE[code] : 0);
                continue;
            }
            if (c == 0xFD) {
                i++;
                continue;
            }
            String letter = c == 0xFE || c == 0xFA || c == 0xFB ? " " : LETTERS[c];
            if (letter == null)
                return null;
            for (int k = 0; k < letter.length(); k++)
                page.at.add(i);
            out.append(letter);
            if (c == 0xFB)
                page.starts.add(out.length());
        }
        return null;
    }

    private static final Pattern LOUD = Pattern.compile("(?<![\\p{L}])\\p{Lu}[\\p{Lu}é]{2,}(?![\\p{L}])");
    private static final Pattern SHOUT = Pattern.compile("(?<=^|[.!?…] )\\p{Lu}[\\p{Lu}',]*(?: [\\p{Lu}',]+){2,}(?=[.!?…])");
    private static final Set<String> SHORT = new HashSet<>(java.util.Arrays.asList("EXP", "DNA", "PKMN", "EVS", "IVS", "KO'D", "III", "VIII", "VII", "USA", "GBA", "HMS", "TMS"));

    /** POKéMON, PROF. BIRCH: the old games shout every name, the translator wants Pokémon, Prof. Birch. Same length. */
    static String quiet(String words)
    {
        if (!words.matches("(?s).*\\b[a-z]{2,}.*"))
            return words;
        // A sentence shouted whole is not made of names.
        StringBuffer calm = new StringBuffer();
        Matcher all = SHOUT.matcher(words);
        while (all.find()) {
            String w = all.group();
            all.appendReplacement(calm, Matcher.quoteReplacement(w.charAt(0) + w.substring(1).toLowerCase(java.util.Locale.ROOT)));
        }
        words = all.appendTail(calm).toString();
        StringBuffer out = new StringBuffer();
        Matcher m = LOUD.matcher(words);
        while (m.find()) {
            String w = m.group();
            m.appendReplacement(out, SHORT.contains(w) ? w : w.charAt(0) + w.substring(1).toLowerCase(java.util.Locale.ROOT));
        }
        return m.appendTail(out).toString();
    }

    // ------------------------------------------------- the window

    /** The window of the dialogue, { x, y, width, height, screen } in tiles; null without. */
    private int[] box()
    {
        if (mRuby)
            return rubyBox();
        int[] best = null;
        for (int screen = 0; screen < 32; screen++) {
            int base = VRAM + screen * 0x800;
            for (int y = 0; y < 20; y++)
                for (int x = 0; x < 5; x++) {
                    int first = u16(base + (y * 32 + x) * 2);
                    if (x > 0 && first == u16(base + (y * 32 + x - 1) * 2) + 1)
                        continue;
                    int w = 1;
                    while (x + w < 30 && u16(base + (y * 32 + x + w) * 2) == first + w)
                        w++;
                    if (w < 20)
                        continue;
                    int h = 1;
                    while (y + h < 20 && u16(base + ((y + h) * 32 + x) * 2) == first + w * h
                        && u16(base + ((y + h) * 32 + x + w - 1) * 2) == first + w * h + w - 1)
                        h++;
                    // The lowest of the wide and short ones.
                    if (h >= 3 && h <= 6 && (best == null || y > best[1]))
                        best = new int[] { x, y, w, h, screen };
                }
        }
        return best;
    }

    /** Ruby and Sapphire: the sides of the frame, the same four rows one under the other. */
    private int[] rubyBox()
    {
        for (int screen = 0; screen < 32; screen++) {
            int base = VRAM + screen * 0x800;
            for (int y = 16; y >= 0; y--)
                for (int x = 0; x < 5; x++) {
                    int left = u16(base + (y * 32 + x) * 2);
                    if (left == 0)
                        continue;
                    for (int w = 20; x + w < 30; w++) {
                        int h = 0;
                        while (h < 4 && u16(base + ((y + h) * 32 + x) * 2) == left && u16(base + ((y + h) * 32 + x + w) * 2) == left + 2)
                            h++;
                        if (h == 4)
                            return new int[] { x + 1, y, w - 1, 4, screen };
                    }
                }
        }
        return null;
    }
}
