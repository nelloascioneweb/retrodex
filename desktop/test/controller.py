"""A virtual controller (PlayStation 4) that presses its buttons one after the
other, for test/window.mjs on GitHub's Windows machine (needs the ViGEm driver;
Windows Server has no driver for the Xbox 360 one).
    python controller.py FOLDER_WITH_VGAMEPAD
"""
import subprocess
import sys
import time

sys.path.insert(0, sys.argv[1])
import vgamepad as vg  # noqa: E402


def plug_in():
    """Right after its installation the driver may not be ready yet."""
    for _ in range(10):
        try:
            return vg.VDS4Gamepad()
        except Exception as e:  # noqa: BLE001
            print("not ready:", e, flush=True)
            time.sleep(1)
    subprocess.run(["pnputil", "/enum-devices", "/problem"], check=False)
    sys.exit("The virtual controller cannot be connected")


pad = plug_in()
B = vg.DS4_BUTTONS
D = vg.DS4_DPAD_DIRECTIONS
BUTTONS = [
    B.DS4_BUTTON_CROSS, B.DS4_BUTTON_CIRCLE, B.DS4_BUTTON_SQUARE, B.DS4_BUTTON_TRIANGLE,
    B.DS4_BUTTON_SHOULDER_LEFT, B.DS4_BUTTON_SHOULDER_RIGHT, B.DS4_BUTTON_SHARE, B.DS4_BUTTON_OPTIONS,
]
ARROWS = [
    D.DS4_BUTTON_DPAD_NORTH, D.DS4_BUTTON_DPAD_SOUTH, D.DS4_BUTTON_DPAD_WEST, D.DS4_BUTTON_DPAD_EAST,
]
# On this controller a stick goes from 0 (left, up) to 255.
OTHERS = [
    lambda: pad.left_trigger(255),
    lambda: pad.right_trigger(255),
    lambda: pad.left_joystick(0, 128),
    lambda: pad.left_joystick(255, 128),
    lambda: pad.left_joystick(128, 0),
    lambda: pad.left_joystick(128, 255),
]
PRESSES = [lambda b=b: pad.press_button(b) for b in BUTTONS]
PRESSES += [lambda d=d: pad.directional_pad(d) for d in ARROWS]
print("controller connected", flush=True)
while True:
    for press in PRESSES + OTHERS:
        press()
        pad.update()
        time.sleep(0.3)
        pad.reset()
        pad.update()
        time.sleep(0.1)
