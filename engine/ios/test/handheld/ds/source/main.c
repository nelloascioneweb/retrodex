// Tiny DS program for the iOS simulator check (built in CI with devkitARM).
// Top screen: a frame counter and the buttons held; bottom screen: the last
// touch. Screenshots show that the DS core runs, reads the pad and the touch.
// The upper screen is red, the lower one blue; once touched, red and green of
// the lower one are the point in eighths (cloud/phone-test/screens.mjs).
// A cheat that writes 12345678 at 02300000 turns the upper screen yellow.
#include <nds.h>
#include <stdio.h>

int main(int argc, char *argv[]) {
	PrintConsole top, bottom;
	videoSetMode(MODE_0_2D);
	videoSetModeSub(MODE_0_2D);
	vramSetBankA(VRAM_A_MAIN_BG);
	vramSetBankC(VRAM_C_SUB_BG);
	consoleInit(&top, 3, BgType_Text4bpp, BgSize_T_256x256, 31, 0, true, true);
	consoleInit(&bottom, 3, BgType_Text4bpp, BgSize_T_256x256, 31, 0, false, true);

	BG_PALETTE[0] = RGB15(12, 0, 0);
	BG_PALETTE_SUB[0] = RGB15(0, 0, 12);

	unsigned frame = 0, presses = 0;
	int tx = -1, ty = -1;
	// The cheat writes to the memory, behind the cache of this processor.
	volatile u32 *cheat = (volatile u32 *)0x02300000;
	*cheat = 0;
	DC_FlushRange((void *)cheat, 32);
	while (pmMainLoop()) {
		swiWaitForVBlank();
		scanKeys();
		u32 held = keysHeld();
		if (keysDown() & (KEY_A | KEY_START)) presses++;
		if (held & KEY_TOUCH) {
			touchPosition t;
			touchRead(&t);
			tx = t.px; ty = t.py;
			BG_PALETTE_SUB[0] = RGB15(tx >> 3, ty >> 3, 31);
		}
		DC_InvalidateRange((void *)cheat, 32);
		BG_PALETTE[0] = *cheat == 0x12345678 ? RGB15(31, 31, 0) : RGB15(12, 0, 0);
		*cheat = 0;
		DC_FlushRange((void *)cheat, 32);
		frame++;
		consoleSelect(&top);
		printf("\x1b[2;2HRetrodex DS test");
		printf("\x1b[4;2Hframe %u      ", frame);
		printf("\x1b[6;2Hpresses %u    ", presses);
		printf("\x1b[8;2Hkeys %08lx", (unsigned long)held);
		consoleSelect(&bottom);
		printf("\x1b[2;2HTouch screen");
		printf("\x1b[4;2Htouch %3d,%3d", tx, ty);
	}
	return 0;
}
