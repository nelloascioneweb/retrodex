// Plays cheats.gba in an mGBA libretro core and turns cheats on and off: each
// one must work, and leave nothing behind when it is off. Fails on mGBA 0.10.5
// without emulators/patches/mgba/0002-*.patch.
//   cc -o cheats-check cheats-check.c -ldl
//   ./cheats-check mgba_libretro.so cheats.gba
#include <dlfcn.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

struct retro_game_info { const char* path; const void* data; size_t size; const char* meta; };

static bool env(unsigned cmd, void* data) { (void) data; return cmd == 10; } // SET_PIXEL_FORMAT
static void video(const void* d, unsigned w, unsigned h, size_t p) { (void) d; (void) w; (void) h; (void) p; }
static void audio(int16_t l, int16_t r) { (void) l; (void) r; }
static size_t audioBatch(const int16_t* d, size_t f) { (void) d; return f; }
static void poll(void) {}
static int16_t input(unsigned p, unsigned d, unsigned i, unsigned id) { (void) p; (void) d; (void) i; (void) id; return 0; }

static void (*run)(void);
static void (*reset)(void);
static void (*set)(unsigned, bool, const char*);
static void* (*memory)(unsigned);
static int failed;

static void expect(const char* what, int money, int price, int answer) {
	for (int i = 0; i < 10; ++i) run();
	const uint8_t* save = memory(0);
	int before = save[3];
	for (int i = 0; i < 33; ++i) run();
	bool alive = save[3] != before;
	bool ok = save[0] == money && save[1] == price && save[2] == answer && alive;
	printf("%s %s: money %02x price %02x answer %02x%s\n", ok ? "ok  " : "FAIL", what, save[0], save[1], save[2], alive ? "" : ", the game stopped");
	failed |= !ok;
}

#define SYM(name) dlsym(core, #name)

int main(int argc, char** argv) {
	setbuf(stdout, NULL);
	if (argc != 3) { fprintf(stderr, "usage: %s core.so cheats.gba\n", argv[0]); return 2; }
	void* core = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
	if (!core) { fprintf(stderr, "%s\n", dlerror()); return 2; }
	((void (*)(bool (*)(unsigned, void*))) SYM(retro_set_environment))(env);
	((void (*)(void (*)(const void*, unsigned, unsigned, size_t))) SYM(retro_set_video_refresh))(video);
	((void (*)(void (*)(int16_t, int16_t))) SYM(retro_set_audio_sample))(audio);
	((void (*)(size_t (*)(const int16_t*, size_t))) SYM(retro_set_audio_sample_batch))(audioBatch);
	((void (*)(void (*)(void))) SYM(retro_set_input_poll))(poll);
	((void (*)(int16_t (*)(unsigned, unsigned, unsigned, unsigned))) SYM(retro_set_input_state))(input);
	((void (*)(void)) SYM(retro_init))();
	FILE* f = fopen(argv[2], "rb");
	if (!f) { perror(argv[2]); return 2; }
	static uint8_t rom[1 << 20];
	size_t size = fread(rom, 1, sizeof(rom), f);
	fclose(f);
	struct retro_game_info game = { argv[2], rom, size, NULL };
	if (!((bool (*)(const struct retro_game_info*)) SYM(retro_load_game))(&game)) { fprintf(stderr, "load failed\n"); return 2; }
	run = (void (*)(void)) SYM(retro_run);
	reset = (void (*)(void)) SYM(retro_cheat_reset);
	set = (void (*)(unsigned, bool, const char*)) SYM(retro_cheat_set);
	memory = (void* (*)(unsigned)) SYM(retro_get_memory_data);
	for (int i = 0; i < 60; ++i) run();

	const char* money = "82000000 00FF";          // CodeBreaker: the money is always 255
	const char* master = "10000300 0007";         // CodeBreaker: a master code
	const char* price = "60000188 00000022";      // GameShark, not encrypted: the price is 0x22
	expect("no cheat", 0x64, 0x11, 0x33);
	set(0, true, money);
	expect("money", 0xFF, 0x11, 0x33);
	reset();
	expect("money off", 0x64, 0x11, 0x33);
	set(0, false, money);
	expect("a cheat that is off", 0x64, 0x11, 0x33);
	reset();
	set(0, true, price);
	expect("price", 0x64, 0x22, 0x33);
	reset();
	expect("price off", 0x64, 0x11, 0x33);
	set(0, true, "10000300 0007+82000000 00FF");
	expect("master code and money in one", 0xFF, 0x11, 0x33);
	reset();
	expect("both off", 0x64, 0x11, 0x33);
	set(0, true, master);
	set(1, true, money);
	set(2, true, price);
	expect("three cheats of two kinds", 0xFF, 0x22, 0x33);
	reset();
	set(0, true, master);
	set(1, true, price);
	expect("one of the three off", 0x64, 0x22, 0x33);
	reset();
	expect("all off", 0x64, 0x11, 0x33);
	set(0, true, master);
	reset();
	((void (*)(void)) SYM(retro_reset))();
	expect("restarted", 0x64, 0x11, 0x33);
	set(0, true, "zzz");
	set(1, true, "");
	expect("not a code", 0x64, 0x11, 0x33);
	return failed;
}
