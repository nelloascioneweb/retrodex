package com.mkxpz.gamepad;

import android.annotation.SuppressLint;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Rect;
import android.graphics.RectF;
import android.view.View;

/**
 * A picture in place of a game, for "Button and screen layout" opened from
 * the Settings: no game runs there, and the buttons are placed around what
 * a game would show. One screen, or the two of a DS one above the other in
 * {@link #picture()}, as {@link PadEditor#setPicture} takes them.
 * The iPhone twin is RetrodexSampleGame in ios/RetrodexPadEditor.mm.
 */
@SuppressLint("ViewConstructor")
public class SampleGame extends View
{
    private static final int TILE = 16;

    private final Bitmap picture;
    private final int count;
    private final Paint paint = new Paint();
    private RectF[] places = {};

    /** @param width, height of one screen, in the game's own pixels */
    public SampleGame(Context context, int width, int height, int count)
    {
        super(context);
        this.count = count;
        picture = Bitmap.createBitmap(width, height * count, Bitmap.Config.ARGB_8888);
        Canvas c = new Canvas(picture);
        for (int i = 0; i < count; i++) {
            c.save();
            c.translate(0, i * height);
            c.clipRect(0, 0, width, height);
            if (i == 0)
                map(c, width, height);
            else
                menu(c, width, height);
            c.restore();
        }
        paint.setFilterBitmap(false);
    }

    public Bitmap picture() { return picture; }

    /** Where each screen is drawn, in this view. */
    public void put(RectF... places)
    {
        this.places = places;
        invalidate();
    }

    @Override
    protected void onDraw(Canvas c)
    {
        int part = picture.getHeight() / count;
        for (int i = 0; i < places.length && i < count; i++)
            c.drawBitmap(picture, new Rect(0, i * part, picture.getWidth(), (i + 1) * part), places[i], paint);
    }

    /** A path across a meadow, somebody on it, and a box of text. */
    private static void map(Canvas c, int w, int h)
    {
        Paint p = new Paint();
        for (int y = 0; y < h; y += TILE)
            for (int x = 0; x < w; x += TILE) {
                p.setColor((x / TILE * 7 + y / TILE * 13) % 5 == 0 ? 0xFF3F9A4E : 0xFF48A858);
                c.drawRect(x, y, x + TILE, y + TILE, p);
            }
        p.setColor(0xFFD9C58A);
        c.drawRect(w / 2f - TILE, 0, w / 2f + TILE, h, p);
        c.drawRect(0, h / 2f, w, h / 2f + 2 * TILE, p);
        p.setColor(0xFF2E6B3A);
        for (int i = 0; i < 6; i++) {
            int x = TILE * (1 + i * 5) % (w - TILE), y = TILE * (1 + (i * 5) % 4);
            c.drawRect(x, y, x + TILE, y + TILE, p);
        }
        p.setColor(0xFF5B3FD9);
        c.drawRect(w / 2f - 6, h / 2f - 4, w / 2f + 6, h / 2f + 10, p);
        p.setColor(0xFFF3C9A0);
        c.drawRect(w / 2f - 5, h / 2f - 12, w / 2f + 5, h / 2f - 3, p);
        p.setColor(0xFFFFFFFF);
        c.drawRect(6, h - 38, w - 6, h - 6, p);
        p.setColor(0xFF8A8A8A);
        c.drawRect(14, h - 28, w * 0.6f, h - 24, p);
        c.drawRect(14, h - 18, w * 0.4f, h - 14, p);
    }

    /** The touch screen of a DS: four big keys. */
    private static void menu(Canvas c, int w, int h)
    {
        Paint p = new Paint();
        for (int y = 0; y < h; y += TILE)
            for (int x = 0; x < w; x += TILE) {
                p.setColor((x / TILE + y / TILE) % 2 == 0 ? 0xFF243656 : 0xFF20304A);
                c.drawRect(x, y, x + TILE, y + TILE, p);
            }
        p.setColor(0xFF7A62F0);
        float kw = w * 0.4f, kh = h * 0.34f, gx = (w - 2 * kw) / 3, gy = (h - 2 * kh) / 3;
        for (int i = 0; i < 4; i++) {
            float x = gx + (i % 2) * (kw + gx), y = gy + (i / 2) * (kh + gy);
            c.drawRoundRect(new RectF(x, y, x + kw, y + kh), 8, 8, p);
        }
    }
}
