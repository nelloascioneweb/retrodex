package com.mkxpz.gamepad;

import android.annotation.SuppressLint;
import android.content.Context;
import android.graphics.Rect;
import android.graphics.RectF;
import android.view.View;
import android.view.ViewGroup;
import android.view.LayoutInflater;
import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.animation.AlphaAnimation;
import android.widget.RelativeLayout;

import com.mkxpz.R;
import com.mkxpz.utils.ViewUtils;

import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Objects;

public class Gamepad
{
    private GamepadConfig mGamepadConfig = null;
    private boolean mInvisible = false;
    // Retrodex: the phone upright (Settings, "Games screen"), with a layout and saved places of its own.
    private boolean mUpright = false;

    private OnKeyDownListener mOnKeyDownListener = key -> {};
    private OnKeyUpListener mOnKeyUpListener = key -> {};

    public interface OnKeyDownListener
    {
        void onKeyDown(int key);
    }

    public interface OnKeyUpListener
    {
        void onKeyUp(int key);
    }

    public void setOnKeyDownListener(OnKeyDownListener onKeyDownListener)
    {
        mOnKeyDownListener = onKeyDownListener;
    }

    public void setOnKeyUpListener(OnKeyUpListener onKeyUpListener)
    {
        mOnKeyUpListener = onKeyUpListener;
    }

    private RelativeLayout mGamepadLayout;

    // Gamepad buttons
    private GamepadButton gpadBtnA;
    private GamepadButton gpadBtnB;
    private GamepadButton gpadBtnX;
    private GamepadButton gpadBtnY;
    private GamepadButton gpadBtnL;
    private GamepadButton gpadBtnR;
    private GamepadButton gpadBtnStart;
    private GamepadButton gpadBtnSelect;
    private GamepadButton gpadBtnSpeed;
    private GamepadDPad gpadDPad;

    // Retrodex: the player can move the buttons (PadEditor). The layout file
    // says where they are at first; nothing is touched until one is moved.
    private Context mContext;
    private ViewGroup mParent;
    private PadStore mStore;
    private final Map<String, RectF> mHome = new LinkedHashMap<>();
    private int mWidth = 0, mHeight = 0;
    private boolean mMoved = false;
    private boolean mEditing = false;
    private Runnable mOnHomeChanged = () -> {};
    // "1x", "2x" or "3x", from the preload; null in a game with a speed of its own.
    private String mSpeed = null;

    public void init(GamepadConfig gpadConfig, boolean invisible, boolean upright)
    {
        mGamepadConfig = gpadConfig;
        mInvisible = invisible;
        mUpright = upright;
    }

    /** The name under which the places of these buttons are saved. */
    public String kind() { return mUpright ? PadStore.RPG_PORTRAIT : PadStore.RPG; }

    @SuppressLint("ClickableViewAccessibility")
    public void attachTo(Context context, ViewGroup viewGroup)
    {
        mContext = context;
        mParent = viewGroup;
        mStore = new PadStore(context);
        build(-1);
    }

    @SuppressLint("ClickableViewAccessibility")
    private void build(int index)
    {
        // Setup layout of in-screen gamepad
        LayoutInflater inflater = (LayoutInflater) mContext.getSystemService(Context.LAYOUT_INFLATER_SERVICE);
        ViewGroup layout = (ViewGroup) inflater.inflate(mUpright ? R.layout.gamepad_layout_upright : R.layout.gamepad_layout, mParent, false);
        mParent.addView(layout, index);
        mGamepadLayout = layout.findViewById(R.id.gamepad_layout);
        mMoved = false;
        mWidth = mHeight = 0;
        mGamepadLayout.addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> v.post(() -> sizeChanged(v)));

        if (mInvisible) {
            mGamepadLayout.setAlpha(0);
        }

        // Setup D-Pad and buttons
        gpadDPad = layout.findViewById(R.id.dpad);
        gpadBtnA = layout.findViewById(R.id.button_A);
        gpadBtnB = layout.findViewById(R.id.button_B);
        gpadBtnX = layout.findViewById(R.id.button_X);
        gpadBtnY = layout.findViewById(R.id.button_Y);
        gpadBtnL = layout.findViewById(R.id.button_L);
        gpadBtnR = layout.findViewById(R.id.button_R);
        gpadBtnStart = layout.findViewById(R.id.button_START);
        gpadBtnSelect = layout.findViewById(R.id.button_SELECT);
        gpadBtnSpeed = layout.findViewById(R.id.button_SPEED);

        // Setup in-screen gamepad listeners
        mGamepadLayout.setOnTouchListener((view, motionEvent) -> false);
        gpadDPad.setOnKeyDownListener(key -> mOnKeyDownListener.onKeyDown(key));
        gpadDPad.setOnKeyUpListener(key -> mOnKeyUpListener.onKeyUp(key));

        // Configure gamepad
        gpadDPad.isDiagonal = mGamepadConfig.diagonalMovement;

        // Setup buttons for gamepad
        initGamepadButtons();

        // Apply scale and opacity from gamepad config
        ViewUtils.resize(mGamepadLayout, mGamepadConfig.scale);
        ViewUtils.changeOpacity(mGamepadLayout, mGamepadConfig.opacity);
    }

    /** Places of the buttons once the layout knows its size, and again when the size changes. */
    private void sizeChanged(View layout)
    {
        int w = layout.getWidth(), h = layout.getHeight();
        if (layout != mGamepadLayout || w <= 0 || h <= 0 || (w == mWidth && h == mHeight))
            return;
        if (mMoved) {
            // The layout file places them for the new size, then they are moved again.
            int index = mParent.indexOfChild(mGamepadLayout);
            mParent.removeView(mGamepadLayout);
            build(index);
            if (mEditing)
                mGamepadLayout.setVisibility(View.INVISIBLE);
            return;
        }
        mWidth = w;
        mHeight = h;
        mHome.clear();
        for (Map.Entry<String, GamepadButton> k : buttons().entrySet()) {
            Rect r = new Rect(0, 0, k.getValue().getWidth(), k.getValue().getHeight());
            mGamepadLayout.offsetDescendantRectToMyCoords(k.getValue(), r);
            mHome.put(k.getKey(), new RectF(r));
        }
        update();
        mOnHomeChanged.run();
    }

    private Map<String, GamepadButton> buttons()
    {
        Map<String, GamepadButton> all = new LinkedHashMap<>();
        all.put(PadLayout.DPAD, gpadDPad);
        all.put("A", gpadBtnA);
        all.put("B", gpadBtnB);
        all.put("X", gpadBtnX);
        all.put("Y", gpadBtnY);
        all.put("L", gpadBtnL);
        all.put("R", gpadBtnR);
        all.put("SELECT", gpadBtnSelect);
        all.put("START", gpadBtnStart);
        if (mSpeed != null)
            all.put(PadLayout.SPEED, gpadBtnSpeed);
        return all;
    }

    /** The buttons where the app puts them, or null before the first layout. */
    public PadLayout homeLayout()
    {
        if (mHome.isEmpty())
            return null;
        PadLayout p = new PadLayout(mWidth, mHeight, Math.min(mWidth, mHeight) / 300.0);
        for (Map.Entry<String, RectF> k : mHome.entrySet()) {
            RectF r = k.getValue();
            p.add(k.getKey(), r.left, r.top, r.width(), r.height(), k.getKey().length() == 1 && "ABXY".contains(k.getKey()));
        }
        return p;
    }

    public void setOnHomeChanged(Runnable action) { mOnHomeChanged = action; }

    /** The speed of the game, as the preload says it: "1x", "2x", "3x", or null without one. */
    public void setSpeed(String speed)
    {
        if (mGamepadLayout == null || Objects.equals(speed, mSpeed))
            return;
        boolean known = mSpeed != null;
        mSpeed = speed;
        if (known && speed != null) {
            showSpeed();
            return;
        }
        // One button more, or less: its place too.
        mWidth = mHeight = 0;
        sizeChanged(mGamepadLayout);
    }

    private void showSpeed()
    {
        // Where the player had moved another button before there was this one:
        // the page of the controls has the speed too, and "Button layout"
        // shows both to part them.
        boolean hidden = mSpeed == null;
        PadLayout p = homeLayout();
        if (p != null && mMoved) {
            p.load(mStore.load(kind()));
            for (String pair : p.clashes())
                hidden |= Arrays.asList(pair.split("\\|")).contains(PadLayout.SPEED);
        }
        gpadBtnSpeed.setVisibility(hidden ? View.INVISIBLE : View.VISIBLE);
        if (mSpeed == null)
            return;
        gpadBtnSpeed.setForegroundText(mSpeed);
        gpadBtnSpeed.setBackgroundResource(mSpeed.equals("1x") ? R.drawable.gamepad_button_square : R.drawable.gamepad_button_lit);
    }

    /** Puts the buttons as saved. */
    public void update()
    {
        String saved = mStore.load(kind());
        PadLayout p = homeLayout();
        if (p == null)
            return;
        if (saved.isEmpty() && !mMoved) {
            showSpeed();
            return;
        }
        p.load(saved);
        mMoved = true;
        for (Map.Entry<String, GamepadButton> b : buttons().entrySet()) {
            PadLayout.Key k = p.key(b.getKey());
            GamepadButton v = b.getValue();
            // Out of its group in the layout file: a parent only passes on the touches inside it.
            ((ViewGroup) v.getParent()).removeView(v);
            RelativeLayout.LayoutParams lp = new RelativeLayout.LayoutParams((int) Math.round(k.w), (int) Math.round(k.h));
            lp.addRule(RelativeLayout.ALIGN_PARENT_LEFT);
            lp.addRule(RelativeLayout.ALIGN_PARENT_TOP);
            lp.leftMargin = (int) Math.round(k.x - k.w / 2);
            lp.topMargin = (int) Math.round(k.y - k.h / 2);
            if (v != gpadDPad)
                v.setTextScale(k.size / 100f);
            mGamepadLayout.addView(v, lp);
        }
        showSpeed();
    }

    /** True on a button the player moved (the menu's swipe from the edge must not start there). */
    public boolean isMovedButtonAt(float x, float y)
    {
        if (!mMoved)
            return false;
        for (GamepadButton v : buttons().values())
            if (v.getVisibility() == View.VISIBLE && x >= v.getLeft() && x < v.getRight() && y >= v.getTop() && y < v.getBottom())
                return true;
        return false;
    }

    /** While the player moves the buttons, the editor draws them. */
    public void setEditing(boolean editing)
    {
        mEditing = editing;
        mGamepadLayout.clearAnimation();
        mGamepadLayout.setVisibility(editing ? View.INVISIBLE : View.VISIBLE);
    }

    private void setGamepadButtonKey(GamepadButton gpadBtn, Integer keycode, String btnLabel)
    {
        // Retrodex: show the Nintendo-style button name, not the keyboard key.
        gpadBtn.setForegroundText(btnLabel);
        gpadBtn.setKey(keycode);
        gpadBtn.setOnKeyDownListener(key -> mOnKeyDownListener.onKeyDown(key));
        gpadBtn.setOnKeyUpListener(key -> mOnKeyUpListener.onKeyUp(key));
    }

    public void showView()
    {
        if (mGamepadLayout != null) {
            if (mGamepadLayout.getAlpha() == 0)
                mGamepadLayout.setAlpha(1);
            mInvisible = false;

            AlphaAnimation anim = new AlphaAnimation(0.0f, 1.0f);
            anim.setDuration(250);
            anim.setFillAfter(true);
            mGamepadLayout.startAnimation(anim);
        }
    }

    public void hideView()
    {
        if (mGamepadLayout != null) {
            mInvisible = true;
            AlphaAnimation anim = new AlphaAnimation(1.0f, 0.0f);
            anim.setDuration(500);
            anim.setFillAfter(true);
            mGamepadLayout.startAnimation(anim);
        }
    }

    private void initGamepadButtons()
    {
        setGamepadButtonKey(gpadBtnA, mGamepadConfig.keycodeA, "A");
        setGamepadButtonKey(gpadBtnB, mGamepadConfig.keycodeB, "B");
        setGamepadButtonKey(gpadBtnX, mGamepadConfig.keycodeX, "X");
        setGamepadButtonKey(gpadBtnY, mGamepadConfig.keycodeY, "Y");
        setGamepadButtonKey(gpadBtnL, mGamepadConfig.keycodeL, "L");
        setGamepadButtonKey(gpadBtnR, mGamepadConfig.keycodeR, "R");
        setGamepadButtonKey(gpadBtnStart, mGamepadConfig.keycodeStart, "START");
        setGamepadButtonKey(gpadBtnSelect, mGamepadConfig.keycodeSelect, "SELECT");
        setGamepadButtonKey(gpadBtnSpeed, mGamepadConfig.keycodeSpeed, mSpeed);
    }

    /**
     * Returns true when {@code keycode} is one of Android's gamepad button
     * keycodes (face, shoulder, thumb-stick or start/select buttons), as
     * opposed to DPAD or other keys.
     */
    private boolean isGamepadButtonKeycode(int keycode)
    {
        return (keycode >= KeyEvent.KEYCODE_BUTTON_A && keycode <= KeyEvent.KEYCODE_BUTTON_MODE)
            || (keycode >= KeyEvent.KEYCODE_BUTTON_1 && keycode <= KeyEvent.KEYCODE_BUTTON_16);
    }

    public boolean processGamepadEvent(KeyEvent evt)
    {
        InputDevice device = evt.getDevice();

        if (device == null)
            return false;

        int sources = device.getSources();

        if (
            ((sources & InputDevice.SOURCE_GAMEPAD) != InputDevice.SOURCE_GAMEPAD) &&
            ((sources & InputDevice.SOURCE_DPAD) != InputDevice.SOURCE_DPAD)
        )
            return false;

        int keycode = evt.getKeyCode();

        // Physical gamepad buttons are handled natively by SDL, which turns
        // them into SDL_CONTROLLERBUTTON* events that mkxp-z's input system
        // already understands. Forwarding them here as raw keyboard keycodes
        // would only produce SDL_SCANCODE_UNKNOWN and swallow the press.
        if (isGamepadButtonKeycode(keycode))
            return false;

        switch (evt.getAction())
        {
            case MotionEvent.ACTION_DOWN:
                mOnKeyDownListener.onKeyDown(keycode);
                break;

            case MotionEvent.ACTION_CANCEL:
            case MotionEvent.ACTION_UP:
                mOnKeyUpListener.onKeyUp(keycode);
                break;
        }

        return true;
    }

    public boolean processDPadEvent(MotionEvent evt)
    {
        InputDevice device = evt.getDevice();

        if (device == null)
            return false;

        int sources = device.getSources();

        if (((sources & InputDevice.SOURCE_DPAD) != InputDevice.SOURCE_DPAD))
            return false;

        float xAxis = evt.getAxisValue(MotionEvent.AXIS_HAT_X);
        float yAxis = evt.getAxisValue(MotionEvent.AXIS_HAT_Y);

        Integer keycode = null;

        if (Float.compare(yAxis, -1.0f) == 0)
            keycode = KeyEvent.KEYCODE_DPAD_UP;
        else if (Float.compare(yAxis, 1.0f) == 0)
            keycode = KeyEvent.KEYCODE_DPAD_DOWN;
        else if (Float.compare(xAxis, -1.0f) == 0)
            keycode = KeyEvent.KEYCODE_DPAD_LEFT;
        else if (Float.compare(xAxis, 1.0f) == 0)
            keycode = KeyEvent.KEYCODE_DPAD_RIGHT;

        if (keycode == null)
            return false;

        switch (evt.getAction())
        {
            case MotionEvent.ACTION_DOWN:
                mOnKeyDownListener.onKeyDown(keycode);
                break;

            case MotionEvent.ACTION_CANCEL:
            case MotionEvent.ACTION_UP:
                mOnKeyUpListener.onKeyUp(keycode);
                break;
        }

        return true;
    }
}