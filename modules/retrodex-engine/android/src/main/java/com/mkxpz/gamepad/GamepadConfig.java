package com.mkxpz.gamepad;

import android.view.KeyEvent;

public class GamepadConfig
{
    /** In-screen gamepad settings **/

    // Opacity of view elements in percentage (Retrodex: 45)
    public Integer opacity = 45;

    // View elements scale in percentage (default: 100)
    public Integer scale = 100;

    // Whether use diagonal (8-way) movement on D-Pad (default: false)
    public Boolean diagonalMovement = false;

    /**
     * Retrodex: Nintendo-style buttons. Each one sends the keyboard key that
     * mkxp-z binds by default to an RGSS button:
     *   C = KEYCODE_C (confirm), B = KEYCODE_X (back), A = KEYCODE_Z,
     *   X = KEYCODE_A, Z = KEYCODE_D, L = KEYCODE_Q, R = KEYCODE_W.
     * Pokémon Essentials: C = USE, B = BACK, A = ACTION (menu),
     * X = JUMPUP, Z = SPECIAL, L/R = AUX1/AUX2.
     */
    public final Integer keycodeA = KeyEvent.KEYCODE_C;      // A (right): confirm -> RGSS C
    public final Integer keycodeB = KeyEvent.KEYCODE_X;      // B (bottom): back -> RGSS B
    public final Integer keycodeX = KeyEvent.KEYCODE_Z;      // X (top): menu -> RGSS A
    public final Integer keycodeY = KeyEvent.KEYCODE_D;      // Y (left): special -> RGSS Z
    public final Integer keycodeL = KeyEvent.KEYCODE_Q;      // L -> RGSS L
    public final Integer keycodeR = KeyEvent.KEYCODE_W;      // R -> RGSS R
    public final Integer keycodeStart = KeyEvent.KEYCODE_Z;  // Start: menu -> RGSS A
    public final Integer keycodeSelect = KeyEvent.KEYCODE_A; // Select -> RGSS X
    public final Integer keycodeSpeed = KeyEvent.KEYCODE_SCROLL_LOCK; // 1x, 2x, 3x -> RetrodexSpeed in the preload
}
