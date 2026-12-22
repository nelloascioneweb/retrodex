"""A virtual Xbox controller that presses its buttons one after the other,
for test/window.mjs on GitHub's Windows machine (needs the ViGEm driver).
    python controller.py FOLDER_WITH_VGAMEPAD
"""
import sys
import time

sys.path.insert(0, sys.argv[1])
import vgamepad as vg  # noqa: E402

pad = vg.VX360Gamepad()
B = vg.XUSB_BUTTON
BUTTONS = [
    B.XUSB_GAMEPAD_A, B.XUSB_GAMEPAD_B, B.XUSB_GAMEPAD_X, B.XUSB_GAMEPAD_Y,
    B.XUSB_GAMEPAD_LEFT_SHOULDER, B.XUSB_GAMEPAD_RIGHT_SHOULDER, B.XUSB_GAMEPAD_BACK, B.XUSB_GAMEPAD_START,
    B.XUSB_GAMEPAD_DPAD_UP, B.XUSB_GAMEPAD_DPAD_DOWN, B.XUSB_GAMEPAD_DPAD_LEFT, B.XUSB_GAMEPAD_DPAD_RIGHT,
]
OTHERS = [
    lambda: pad.left_trigger(255),
    lambda: pad.right_trigger(255),
    lambda: pad.left_joystick(-32768, 0),
    lambda: pad.left_joystick(32767, 0),
    lambda: pad.left_joystick(0, 32767),
    lambda: pad.left_joystick(0, -32768),
]
print("controller connected", flush=True)
while True:
    for press in [lambda b=b: pad.press_button(b) for b in BUTTONS] + OTHERS:
        press()
        pad.update()
        time.sleep(0.3)
        pad.reset()
        pad.update()
        time.sleep(0.1)
