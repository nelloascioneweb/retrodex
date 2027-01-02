package com.mkxpz;

import android.util.Base64;

import java.nio.charset.StandardCharsets;

/** What GbaText reads, told to Subtitles as the preload of the RPG Maker games tells it. */
public final class GbaWords implements Subtitles.Engine
{
    private final GbaText mReader;
    private volatile String mSaid, mFight = "0";
    private String mLast = "";
    private int mCount = 0;
    private volatile double[] mPicture;

    private final String mNames;

    public GbaWords(byte[] rom)
    {
        mReader = new GbaText(rom);
        mNames = Base64.encodeToString(String.join("\u001f", mReader.names()).getBytes(StandardCharsets.UTF_8), Base64.NO_WRAP);
    }

    public void look(byte[] state)
    {
        mReader.look(state);
        String now = mReader.text == null ? "" : String.join("\u001f", mReader.text, "" + mReader.from, "" + mReader.to,
            "" + mReader.top, "" + mReader.bottom, "", "0");
        mFight = mReader.fight ? "1" : "0";
        if (now.equals(mLast))
            return;
        mLast = now;
        mCount++;
        mSaid = now.isEmpty() ? null : mCount + "|" + Base64.encodeToString(now.getBytes(StandardCharsets.UTF_8), Base64.NO_WRAP) + "|" + mCount;
    }

    @Override public void place(double left, double top, double width, double height) { mPicture = new double[] { left, top, width, height }; }

    @Override public double[] picture() { return mPicture; }

    @Override public String variable(String name)
    {
        return name.equals("RETRODEX_SUBS") ? mSaid : name.equals("RETRODEX_SUBS_FIGHT") ? mFight : name.equals("RETRODEX_SUBS_NAMES") ? mNames : null;
    }
}
