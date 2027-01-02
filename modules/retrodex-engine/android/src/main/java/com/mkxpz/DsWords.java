package com.mkxpz;

import android.util.Base64;
import android.util.Log;

import java.nio.charset.StandardCharsets;

/** What DsText reads, told to Subtitles as the preload of the RPG Maker games tells it. */
public final class DsWords implements Subtitles.Engine
{
    private final DsText mReader;
    private final String mCore, mNames;
    private volatile String mSaid, mFight = "0";
    private String mLast = "";
    private int mCount = 0;
    private volatile double[] mPicture;
    private boolean mOver = false;

    private static native int read(String core, byte[] out);

    private DsWords(DsText reader, String core, String names) { mReader = reader; mCore = core; mNames = names; }

    /** Null for the games it cannot read. */
    public static DsWords of(String code, String core, String names)
    {
        DsText reader = DsText.of(code);
        if (reader == null)
            return null;
        try {
            System.loadLibrary("subsmem");
        } catch (UnsatisfiedLinkError e) {
            Log.w("RetrodexSubs", "No reader for DS games", e);
            return null;
        }
        return new DsWords(reader, core, Base64.encodeToString(names.trim().replaceAll("\\s*\n\\s*", "\u001f").getBytes(StandardCharsets.UTF_8), Base64.NO_WRAP));
    }

    /** False when a picture would say nothing. */
    public synchronized boolean look()
    {
        if (mOver || read(mCore, mReader.room()) <= 0)
            return false;
        mReader.look();
        tell();
        return mReader.text != null;
    }

    public synchronized void seen(int[] picture)
    {
        mReader.seen(picture);
        tell();
    }

    private void tell()
    {
        String now = mReader.text == null ? "" : String.join("\u001f", mReader.text, "" + mReader.from, "" + mReader.to,
            "" + mReader.top, "" + mReader.bottom, "", "0");
        mFight = mReader.fight ? "1" : "0";
        if (now.equals(mLast))
            return;
        mLast = now;
        mCount++;
        mSaid = now.isEmpty() ? null : mCount + "|" + Base64.encodeToString(now.getBytes(StandardCharsets.UTF_8), Base64.NO_WRAP) + "|" + mCount;
    }

    /** Before the core goes: its memory must not be read any more. */
    public synchronized void close() { mOver = true; }

    @Override public void place(double left, double top, double width, double height) { mPicture = new double[] { left, top, width, height }; }

    @Override public double[] picture() { return mPicture; }

    @Override public String variable(String name)
    {
        return name.equals("RETRODEX_SUBS") ? mSaid : name.equals("RETRODEX_SUBS_FIGHT") ? mFight
            : name.equals("RETRODEX_SUBS_NAMES") ? mNames : null;
    }
}
