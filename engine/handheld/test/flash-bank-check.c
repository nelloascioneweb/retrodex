// Loads flash-bank.gba in an mGBA libretro core, takes a save state half way
// through the game's save, loads it again and lets the game finish: the first
// half of the 128 KB flash must stay empty and the second one hold the 300
// bytes. Fails on mGBA 0.10.5 without emulators/patches/mgba/0001-*.patch.
//   cc -o flash-bank-check flash-bank-check.c -ldl
//   ./flash-bank-check mgba_libretro.so flash-bank.gba
#include <dlfcn.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

struct retro_game_info { const char* path; const void* data; size_t size; const char* meta; };
#define RETRO_ENVIRONMENT_GET_LOG_INTERFACE 27
#define RETRO_MEMORY_SAVE_RAM 0
struct retro_log_callback { void (*log)(int level, const char* fmt, ...); };

static void logger(int level, const char* fmt, ...) {
	if (level < 2) return;
	va_list ap; va_start(ap, fmt); vfprintf(stderr, fmt, ap); va_end(ap);
}
static bool env(unsigned cmd, void* data) {
	if (cmd == RETRO_ENVIRONMENT_GET_LOG_INTERFACE) { ((struct retro_log_callback*) data)->log = logger; return true; }
	return cmd == 10; // SET_PIXEL_FORMAT
}
static void video(const void* d, unsigned w, unsigned h, size_t p) { (void) d; (void) w; (void) h; (void) p; }
static void audio(int16_t l, int16_t r) { (void) l; (void) r; }
static size_t audioBatch(const int16_t* d, size_t f) { (void) d; return f; }
static void poll(void) {}
static int16_t input(unsigned p, unsigned d, unsigned i, unsigned id) { (void) p; (void) d; (void) i; (void) id; return 0; }

#define SYM(name) void* name##_p = dlsym(core, #name); if (!name##_p) { fprintf(stderr, "no %s\n", #name); return 2; }

int main(int argc, char** argv) {
	if (argc != 3) { fprintf(stderr, "usage: %s core.so flash-bank.gba\n", argv[0]); return 2; }
	void* core = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
	if (!core) { fprintf(stderr, "%s\n", dlerror()); return 2; }
	SYM(retro_set_environment) SYM(retro_set_video_refresh) SYM(retro_set_audio_sample)
	SYM(retro_set_audio_sample_batch) SYM(retro_set_input_poll) SYM(retro_set_input_state)
	SYM(retro_init) SYM(retro_load_game) SYM(retro_run) SYM(retro_serialize_size)
	SYM(retro_serialize) SYM(retro_unserialize) SYM(retro_get_memory_data) SYM(retro_get_memory_size)
	((void (*)(bool (*)(unsigned, void*))) retro_set_environment_p)(env);
	((void (*)(void (*)(const void*, unsigned, unsigned, size_t))) retro_set_video_refresh_p)(video);
	((void (*)(void (*)(int16_t, int16_t))) retro_set_audio_sample_p)(audio);
	((void (*)(size_t (*)(const int16_t*, size_t))) retro_set_audio_sample_batch_p)(audioBatch);
	((void (*)(void (*)(void))) retro_set_input_poll_p)(poll);
	((void (*)(int16_t (*)(unsigned, unsigned, unsigned, unsigned))) retro_set_input_state_p)(input);
	((void (*)(void)) retro_init_p)();

	FILE* f = fopen(argv[2], "rb");
	if (!f) { perror(argv[2]); return 2; }
	static uint8_t rom[1 << 20];
	size_t size = fread(rom, 1, sizeof(rom), f);
	fclose(f);
	struct retro_game_info game = { argv[2], rom, size, NULL };
	if (!((bool (*)(const struct retro_game_info*)) retro_load_game_p)(&game)) { fprintf(stderr, "load failed\n"); return 2; }

	void (*run)(void) = (void (*)(void)) retro_run_p;
	for (int i = 0; i < 60 + 100; ++i) run(); // 100 of the 300 bytes written
	size_t stateSize = ((size_t (*)(void)) retro_serialize_size_p)();
	void* state = malloc(stateSize);
	if (!((bool (*)(void*, size_t)) retro_serialize_p)(state, stateSize) ||
	    !((bool (*)(const void*, size_t)) retro_unserialize_p)(state, stateSize)) {
		fprintf(stderr, "save state failed\n"); return 2;
	}
	for (int i = 0; i < 200 + 600; ++i) run(); // the rest, and time to put the save back

	const uint8_t* save = ((void* (*)(unsigned)) retro_get_memory_data_p)(RETRO_MEMORY_SAVE_RAM);
	size_t saveSize = ((size_t (*)(unsigned)) retro_get_memory_size_p)(RETRO_MEMORY_SAVE_RAM);
	if (!save || saveSize < 0x20000) { fprintf(stderr, "save of %zu bytes, not 128 KB\n", saveSize); return 1; }
	int first = 0, second = 0;
	for (int i = 0; i < 0x10000; ++i) first += save[i] != 0xFF;
	for (int i = 0; i < 300; ++i) second += save[0x10000 + i] == 0x5A;
	printf("first half: %d bytes changed (0 expected); second half: %d of 300 bytes written\n", first, second);
	if (first || second != 300) { printf("FAIL: the save state sent the game's save to the wrong half of the flash\n"); return 1; }
	printf("ok\n");
	return 0;
}
