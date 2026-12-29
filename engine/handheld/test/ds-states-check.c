// Saves and loads thousands of states of a DS game in a melonDS DS libretro core, at
// every pace: a state now and then, one right after the other, and one loaded as soon
// as another is saved (as Retrodex does, to let the player go back). Fails when the
// core stops for good, or refuses a state.
// The core draws in a thread of its own, and a phone may put that thread aside at any
// instruction. Here it is put aside on purpose, now and then, right after it has woken the
// other one: without emulators/patches/melondsds/0003-*.patch the core then stops within
// a few rounds.
//   cc -rdynamic -o ds-states-check ds-states-check.c -ldl -lpthread
//   ./ds-states-check melondsds_libretro.so own-code.nds 5000
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <semaphore.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

struct retro_game_info { const char* path; const void* data; size_t size; const char* meta; };

struct retro_variable { const char *key, *value; };

static bool env(unsigned cmd, void* data) {
	struct retro_variable* v = data;
	if (cmd == 15 && !strcmp(v->key, "melonds_threaded_renderer")) { v->value = "enabled"; return true; } // its default in the apps
	if (cmd == 9 || cmd == 31) { *(const char**) data = "/tmp"; return true; } // system and save folder
	return cmd == 10 || cmd == 16; // SET_PIXEL_FORMAT, SET_VARIABLES: without it the core asks for no option
}
static void video(const void* d, unsigned w, unsigned h, size_t p) { (void) d; (void) w; (void) h; (void) p; }
static void audio(int16_t l, int16_t r) { (void) l; (void) r; }
static size_t audioBatch(const int16_t* d, size_t f) { (void) d; return f; }
static void poll(void) {}
static int16_t input(unsigned p, unsigned d, unsigned i, unsigned id) { (void) p; (void) d; (void) i; (void) id; return 0; }

static volatile pthread_t player;
static long aside;

// The core's semaphores call this one. The drawing thread wakes the other for each line of
// the picture, then, on another semaphore, for the end of it: it is put aside there.
int sem_post(sem_t* sem) {
	static int (*real)(sem_t*);
	if (!real) real = (int (*)(sem_t*)) dlsym(RTLD_NEXT, "sem_post");
	int r = real(sem);
	if (!player || pthread_equal(pthread_self(), player)) return r;
	static sem_t* before;
	static unsigned lines, pictures;
	bool end = sem != before && lines >= 192;
	lines = sem == before ? lines + 1 : 1;
	before = sem;
	if (end && ++pictures % 16 == 0) {
		++aside;
		usleep(40000);
	}
	return r;
}

static volatile long done;
static const char* volatile doing = "starting";

static void* watch(void* unused) {
	(void) unused;
	for (long last = -1;; last = done) {
		sleep(20);
		if (done != last) continue;
		printf("FAIL the core stopped while %s, after %ld rounds\n", doing, done);
		fflush(stdout);
		_exit(1);
	}
}

#define SYM(name) dlsym(core, #name)

int main(int argc, char** argv) {
	setbuf(stdout, NULL);
	if (argc != 4) { fprintf(stderr, "usage: %s core.so game.nds rounds\n", argv[0]); return 2; }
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
	fseek(f, 0, SEEK_END);
	long size = ftell(f);
	rewind(f);
	uint8_t* rom = malloc(size);
	if (fread(rom, 1, size, f) != (size_t) size) return 2;
	fclose(f);
	struct retro_game_info game = { argv[2], rom, size, NULL };
	if (!((bool (*)(const struct retro_game_info*)) SYM(retro_load_game))(&game)) { fprintf(stderr, "load failed\n"); return 2; }
	void (*run)(void) = (void (*)(void)) SYM(retro_run);
	bool (*save)(void*, size_t) = (bool (*)(void*, size_t)) SYM(retro_serialize);
	bool (*load)(const void*, size_t) = (bool (*)(const void*, size_t)) SYM(retro_unserialize);
	for (int i = 0; i < 60; ++i) run();
	size_t bytes = ((size_t (*)(void)) SYM(retro_serialize_size))();
	uint8_t *first = malloc(bytes), *state = malloc(bytes);
	if (!bytes || !save(first, bytes)) { printf("FAIL no state\n"); return 1; }
	pthread_t watcher;
	pthread_create(&watcher, NULL, watch, NULL);

	player = pthread_self();
	long rounds = atol(argv[3]);
	unsigned dice = 1;
	for (; done < rounds; ++done) {
		dice = dice * 1103515245u + 12345u;
		doing = "playing";
		for (unsigned i = (dice >> 16) % 3; i; --i) run();
		doing = "saving a state";
		if (!save(state, bytes)) { printf("FAIL a state is not saved, round %ld\n", done); return 1; }
		if ((dice >> 20) % 4) continue;
		doing = "loading a state";
		if (!load((dice >> 24) % 2 ? first : state, bytes)) { printf("FAIL a state is not loaded, round %ld\n", done); return 1; }
	}
	doing = "playing on";
	for (int i = 0; i < 600; ++i) run();
	if (!aside) { printf("FAIL the drawing thread was never put aside: this check sees nothing\n"); return 1; }
	printf("ok   %ld states of %zu bytes, some of them loaded, the drawing thread put aside %ld times, and the game goes on\n", rounds, bytes, aside);
	fflush(stdout);
	_exit(0);
}
