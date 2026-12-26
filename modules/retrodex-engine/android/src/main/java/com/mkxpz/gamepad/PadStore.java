package com.mkxpz.gamepad;

import android.content.Context;
import android.util.Log;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;

/**
 * The button positions the player chose, one per kind of game, in
 * files/pad/: small files and not SharedPreferences, because the two players
 * run in processes of their own. They stay on this phone.
 */
public class PadStore
{
    public static final String RPG = "rpg", GBA = "gba", DS_PORTRAIT = "ds-portrait", DS_LANDSCAPE = "ds-landscape";
    /** The same games with the phone upright (Settings, "Games screen"): what was saved sideways stays as it is. */
    public static final String RPG_PORTRAIT = "rpg-portrait", GBA_PORTRAIT = "gba-portrait";
    /** The places of the two screens, kept beside the buttons of the same kind. */
    public static String screens(String kind) { return kind + "-screens"; }

    private static final String OPTIONS = "options";
    private static final String TAG = "Retrodex[Pad]";

    private final File dir;

    public PadStore(Context context)
    {
        dir = new File(context.getFilesDir(), "pad");
    }

    /** Empty when the buttons are where the app puts them. */
    public String load(String kind) { return read(kind); }

    public boolean isChanged(String kind) { return !read(kind).isEmpty(); }

    /** False when it could not be written (storage full). */
    public boolean save(String kind, String text)
    {
        if (text.isEmpty())
            return !file(kind).exists() || file(kind).delete();
        return write(kind, text);
    }

    public void loadOptions(PadLayout p)
    {
        String o = read(OPTIONS);
        if (o.length() != 4)
            return;
        p.guides = o.charAt(0) == '1';
        p.snap = o.charAt(1) == '1';
        p.mirror = o.charAt(2) == '1';
        p.group = o.charAt(3) == '1';
    }

    public void saveOptions(PadLayout p)
    {
        write(OPTIONS, "" + (p.guides ? 1 : 0) + (p.snap ? 1 : 0) + (p.mirror ? 1 : 0) + (p.group ? 1 : 0));
    }

    private File file(String name) { return new File(dir, name + ".txt"); }

    private String read(String name)
    {
        try (InputStream in = new FileInputStream(file(name))) {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] part = new byte[1024];
            for (int n; (n = in.read(part)) > 0 && out.size() < 8192; )
                out.write(part, 0, n);
            return new String(out.toByteArray(), StandardCharsets.UTF_8).trim();
        } catch (IOException e) {
            return "";
        }
    }

    private boolean write(String name, String text)
    {
        // Whole or not at all: written aside, then put in place.
        File part = new File(dir, name + ".part");
        dir.mkdirs();
        try (FileOutputStream out = new FileOutputStream(part)) {
            out.write(text.getBytes(StandardCharsets.UTF_8));
            out.getFD().sync();
        } catch (IOException e) {
            Log.e(TAG, "Cannot write " + part, e);
            part.delete();
            return false;
        }
        return part.renameTo(file(name));
    }
}
