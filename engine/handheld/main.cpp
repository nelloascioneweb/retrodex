/*
 * GBA, GB/GBC and DS games on Windows and Mac: a window for the libretro
 * cores mGBA (MPL-2.0) and melonDS DS (GPL-3.0), the same ones as on the
 * phone, with the same saves and the same 3 save states. Started by the
 * desktop app (desktop/src/engine.ts):
 *
 *   handheld --system gba|gb|gbc|nds --rom FILE --saves DIR --data DIR
 *            --title TEXT --lang it|en|es|fr
 *   handheld --patch ROM PATCH OUT
 *
 * Exit code 0 = closed normally (or OUT written). Anything else = the reason
 * is on stderr; for a patch it is "kind:message" (see RetrodexRomPatch.h).
 *
 * Threads: the core runs on its own thread at the console's speed, whatever
 * the monitor; everything that touches it is queued there and done between two
 * frames. The main thread draws, reads the input and shows the menu.
 */
#include <SDL.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <condition_variable>
#include <cerrno>
#include <chrono>
#include <cstdarg>
#include <cstdio>
#include <cstring>
#include <ctime>
#include <filesystem>
#include <functional>
#include <map>
#include <memory>
#include <mutex>
#include <random>
#include <string>
#include <thread>
#include <vector>

#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <dirent.h>
#include <unistd.h>
#ifdef _WIN32
#include <windows.h>
#endif

#include "../../modules/retrodex-engine/ios/RetrodexCheats.h"
#include "../../modules/retrodex-engine/ios/RetrodexEmuSpeed.h"
#include "../../modules/retrodex-engine/ios/RetrodexFilter.h"
#include "../../modules/retrodex-engine/ios/RetrodexRomPatch.h"
#include "../../modules/retrodex-engine/ios/RetrodexWords.h"
#include "../../modules/retrodex-engine/ios/libretro.h"
#include "ui.h"

using std::string;

static const int SLOTS = 3;
// The quick states of F5 and F8, as slots after those of the menu: the last one,
// which F8 loads, and the two before it. The same files as on the phones.
static const int QUICKS = 3, QUICK = SLOTS + 1;
static const int THUMB = 320;
static const Uint32 AUTOSAVE_MS = 2 * 1000;

// ---------------------------------------------------------------- files

static bool readFile(const string &path, std::vector<uint8_t> &out) {
  FILE *f = fopen(path.c_str(), "rb");
  if (!f) return false;
  out.clear();
  uint8_t buf[65536];
  size_t n;
  while ((n = fread(buf, 1, sizeof buf, f)) > 0) out.insert(out.end(), buf, buf + n);
  bool ok = !ferror(f);
  fclose(f);
  return ok;
}

/** Complete or not at all: a save is never left half written. */
static bool writeFile(const string &path, const void *data, size_t size) {
  const string part = path + ".part";
  FILE *f = fopen(part.c_str(), "wb");
  if (!f) return false;
  bool ok = fwrite(data, 1, size, f) == size && fflush(f) == 0;
  ok = ok && fsync(fileno(f)) == 0;
  ok = fclose(f) == 0 && ok;
#ifdef _WIN32
  ok = ok && MoveFileExA(part.c_str(), path.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH);
#else
  ok = ok && rename(part.c_str(), path.c_str()) == 0;
  if (ok) {
    // Without this a computer that loses power can come back with the old file.
    const size_t slash = path.rfind('/');
    const int dir = open(slash == string::npos ? "." : path.substr(0, slash + 1).c_str(), O_RDONLY);
    if (dir >= 0) {
      fsync(dir);
      close(dir);
    }
  }
#endif
  if (!ok) unlink(part.c_str());
  return ok;
}

/** Takes the place of the file that was there; false without the file to move. */
static bool moveFile(const string &from, const string &to) {
#ifdef _WIN32
  return MoveFileExA(from.c_str(), to.c_str(), MOVEFILE_REPLACE_EXISTING);
#else
  return rename(from.c_str(), to.c_str()) == 0;
#endif
}

static time_t fileTime(const string &path) {
  struct stat st;
  return stat(path.c_str(), &st) == 0 && st.st_size > 0 ? st.st_mtime : 0;
}

// ---------------------------------------------------------------- the core

static struct {
  void *lib;
#define CORE_FUNCTIONS(X) \
  X(void, init, (void)) \
  X(void, deinit, (void)) \
  X(void, get_system_info, (struct retro_system_info *)) \
  X(void, get_system_av_info, (struct retro_system_av_info *)) \
  X(void, set_environment, (retro_environment_t)) \
  X(void, set_video_refresh, (retro_video_refresh_t)) \
  X(void, set_audio_sample, (retro_audio_sample_t)) \
  X(void, set_audio_sample_batch, (retro_audio_sample_batch_t)) \
  X(void, set_input_poll, (retro_input_poll_t)) \
  X(void, set_input_state, (retro_input_state_t)) \
  X(void, set_controller_port_device, (unsigned, unsigned)) \
  X(void, run, (void)) \
  X(void, reset, (void)) \
  X(size_t, serialize_size, (void)) \
  X(bool, serialize, (void *, size_t)) \
  X(bool, unserialize, (const void *, size_t)) \
  X(bool, load_game, (const struct retro_game_info *)) \
  X(void, unload_game, (void)) \
  X(void, cheat_reset, (void)) \
  X(void, cheat_set, (unsigned, bool, const char *)) \
  X(void *, get_memory_data, (unsigned)) \
  X(size_t, get_memory_size, (unsigned))
#define X(ret, name, args) ret(*name) args;
  CORE_FUNCTIONS(X)
#undef X
} core;

static string gSystem, gSaves, gCopies, gData, gTitle, gLang = "en";
// Name and size of the ROM, for "Report a problem" (never its content).
static string gRomName;
static long long gRomSize = -1;
static retro_pixel_format gPixels = RETRO_PIXEL_FORMAT_0RGB1555;
/** Core options: written on the core thread, or before it starts. */
static std::map<string, string> gVars;
static bool gVarsChanged = false;

/** The last frame, 32 bit. */
static std::mutex gVideoLock;
static std::vector<uint32_t> gFrame;
static unsigned gFrameW = 0, gFrameH = 0;
static bool gFrameNew = false;

/** Sound: stereo ring, written by the core thread, read by the sound thread. */
static const size_t RING = 1 << 15;
static int16_t gRing[RING * 2];
static std::atomic<size_t> gRingWrite{0}, gRingRead{0};
static double gRate = 32768;
static std::atomic<double> gFps{60};
static bool gSound = false;
/** 1, 2 or 3 times the console's speed: the player's choice, 1 at every start. */
static std::atomic<int> gSpeed{1};

static std::atomic<uint32_t> gKeys{0}, gPad{0};
static std::atomic<int> gPointerX{0}, gPointerY{0};
static std::atomic<bool> gPointerDown{false};

static std::atomic<bool> gRunning{false}, gPaused{false};
static std::mutex gTaskLock;
static std::vector<std::function<void()>> gTasks;

static void say(const char *format, ...) {
  va_list args;
  va_start(args, format);
  fputs("[handheld] ", stderr);
  vfprintf(stderr, format, args);
  fputc('\n', stderr);
  fflush(stderr);
  va_end(args);
}

static void coreLog(enum retro_log_level level, const char *format, ...) {
  if (level < RETRO_LOG_WARN) return;
  char text[1024];
  va_list args;
  va_start(args, format);
  vsnprintf(text, sizeof text, format, args);
  va_end(args);
  text[strcspn(text, "\r\n")] = 0;
  // melonDS DS warns about every option it does not get.
  if (!strncmp(text, "GBA DMA", 7) || !strncmp(text, "Failed to get value", 19)) return;
  say("core: %s", text);
}

static bool environment(unsigned cmd, void *data) {
  switch (cmd & ~(RETRO_ENVIRONMENT_EXPERIMENTAL | RETRO_ENVIRONMENT_PRIVATE)) {
    case RETRO_ENVIRONMENT_GET_CAN_DUPE:
      if (data) *(bool *)data = true;
      return true;
    case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT: {
      auto f = *(const enum retro_pixel_format *)data;
      if (f != RETRO_PIXEL_FORMAT_0RGB1555 && f != RETRO_PIXEL_FORMAT_XRGB8888 && f != RETRO_PIXEL_FORMAT_RGB565)
        return false;
      gPixels = f;
      return true;
    }
    case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
      *(const char **)data = gData.c_str();
      return true;
    case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY:
      *(const char **)data = gSaves.c_str();
      return true;
    case RETRO_ENVIRONMENT_GET_VARIABLE: {
      auto *v = (struct retro_variable *)data;
      if (!v || !v->key) return false;
      auto it = gVars.find(v->key);
      v->value = it == gVars.end() ? nullptr : it->second.c_str();
      return v->value != nullptr;
    }
    case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE:
      *(bool *)data = gVarsChanged;
      gVarsChanged = false;
      return true;
    case RETRO_ENVIRONMENT_GET_CORE_OPTIONS_VERSION:
      *(unsigned *)data = 2;
      return true;
    case RETRO_ENVIRONMENT_SET_VARIABLES:
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS:
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_INTL:
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_V2:
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_V2_INTL:
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_DISPLAY:
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_UPDATE_DISPLAY_CALLBACK:
    case RETRO_ENVIRONMENT_SET_INPUT_DESCRIPTORS:
    case RETRO_ENVIRONMENT_SET_CONTROLLER_INFO:
    case RETRO_ENVIRONMENT_SET_MEMORY_MAPS:
    case RETRO_ENVIRONMENT_SET_SUBSYSTEM_INFO:
    case RETRO_ENVIRONMENT_SET_SUPPORT_ACHIEVEMENTS:
    case RETRO_ENVIRONMENT_SET_SERIALIZATION_QUIRKS:
    case RETRO_ENVIRONMENT_SET_MINIMUM_AUDIO_LATENCY:
    case RETRO_ENVIRONMENT_SET_PERFORMANCE_LEVEL:
    case RETRO_ENVIRONMENT_SET_CONTENT_INFO_OVERRIDE:
    case RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME:
    case RETRO_ENVIRONMENT_GET_INPUT_BITMASKS:
    case RETRO_ENVIRONMENT_SET_GEOMETRY:
      return true;
    case RETRO_ENVIRONMENT_GET_LOG_INTERFACE:
      ((struct retro_log_callback *)data)->log = coreLog;
      return true;
    case RETRO_ENVIRONMENT_GET_AUDIO_VIDEO_ENABLE:
      if (data) *(int *)data = 3;
      return true;
    case RETRO_ENVIRONMENT_SET_SYSTEM_AV_INFO: {
      auto *av = (const struct retro_system_av_info *)data;
      if (av->timing.fps > 1) gFps = av->timing.fps;
      return true;
    }
    case RETRO_ENVIRONMENT_GET_MESSAGE_INTERFACE_VERSION:
      *(unsigned *)data = 1;
      return true;
    case RETRO_ENVIRONMENT_SET_MESSAGE:
    case RETRO_ENVIRONMENT_SET_MESSAGE_EXT: {
      // Both begin with the text. melonDS DS sends an empty one every frame.
      const char *text = data ? *(const char *const *)data : nullptr;
      if (text && *text) say("core message: %s", text);
      return true;
    }
    case RETRO_ENVIRONMENT_GET_LANGUAGE:
      *(unsigned *)data = gLang == "it"   ? RETRO_LANGUAGE_ITALIAN
                          : gLang == "es" ? RETRO_LANGUAGE_SPANISH
                          : gLang == "fr" ? RETRO_LANGUAGE_FRENCH
                                          : RETRO_LANGUAGE_ENGLISH;
      return true;
    case RETRO_ENVIRONMENT_GET_FASTFORWARDING:
      if (data) *(bool *)data = false;
      return true;
    default:
      return false;
  }
}

static void videoRefresh(const void *data, unsigned width, unsigned height, size_t pitch) {
  if (!data || !width || !height) return; // same frame as before
  std::lock_guard<std::mutex> lock(gVideoLock);
  gFrame.resize((size_t)width * height);
  uint32_t *out = gFrame.data();
  const uint8_t *row = (const uint8_t *)data;
  for (unsigned y = 0; y < height; y++, row += pitch, out += width) {
    const uint16_t *in = (const uint16_t *)row;
    if (gPixels == RETRO_PIXEL_FORMAT_XRGB8888)
      for (unsigned x = 0; x < width; x++) out[x] = ((const uint32_t *)row)[x] | 0xff000000;
    else if (gPixels == RETRO_PIXEL_FORMAT_RGB565)
      for (unsigned x = 0; x < width; x++) {
        uint32_t r = in[x] >> 11, g = (in[x] >> 5) & 63, b = in[x] & 31;
        out[x] = 0xff000000 | (r << 3 | r >> 2) << 16 | (g << 2 | g >> 4) << 8 | (b << 3 | b >> 2);
      }
    else
      for (unsigned x = 0; x < width; x++) {
        uint32_t r = (in[x] >> 10) & 31, g = (in[x] >> 5) & 31, b = in[x] & 31;
        out[x] = 0xff000000 | (r << 3 | r >> 2) << 16 | (g << 3 | g >> 2) << 8 | (b << 3 | b >> 2);
      }
  }
  gFrameW = width;
  gFrameH = height;
  gFrameNew = true;
}

static size_t audioBatch(const int16_t *data, size_t frames) {
  size_t w = gRingWrite.load(std::memory_order_relaxed);
  size_t room = RING - (w - gRingRead.load(std::memory_order_acquire));
  size_t n = std::min(frames, room); // a full ring drops the newest sound
  for (size_t i = 0; i < n; i++) memcpy(&gRing[((w + i) & (RING - 1)) * 2], &data[i * 2], 4);
  gRingWrite.store(w + n, std::memory_order_release);
  return frames;
}

static void audioSample(int16_t left, int16_t right) {
  int16_t pair[2] = {left, right};
  audioBatch(pair, 1);
}

static void SDLCALL soundThread(void *, Uint8 *stream, int len) {
  static retrodex::SpeedSound sound;
  if (gPaused) {
    memset(stream, 0, len);
    return;
  }
  const size_t r = gRingRead.load(std::memory_order_relaxed);
  const size_t waiting = gRingWrite.load(std::memory_order_acquire) - r;
  int16_t *out = (int16_t *)stream;
  const size_t used = sound.read(gRing, RING, r, waiting, gRate, gSpeed, len / 4, [out](size_t i, int16_t left, int16_t right) {
    out[i * 2] = left;
    out[i * 2 + 1] = right;
  });
  gRingRead.store(r + used, std::memory_order_release);
}

static void inputPoll(void) {}

static int16_t inputState(unsigned port, unsigned device, unsigned index, unsigned id) {
  if (port != 0 || index != 0) return 0;
  if (device == RETRO_DEVICE_JOYPAD) {
    uint32_t mask = gKeys | gPad;
    return id == RETRO_DEVICE_ID_JOYPAD_MASK ? (int16_t)mask : (mask >> id) & 1;
  }
  if (device == RETRO_DEVICE_POINTER) switch (id) {
      case RETRO_DEVICE_ID_POINTER_X: return (int16_t)gPointerX;
      case RETRO_DEVICE_ID_POINTER_Y: return (int16_t)gPointerY;
      case RETRO_DEVICE_ID_POINTER_PRESSED:
      case RETRO_DEVICE_ID_POINTER_COUNT: return gPointerDown ? 1 : 0;
    }
  return 0;
}

/** Runs [job] on the core thread between two frames, and waits for it. */
static void onCore(const std::function<void()> &job) {
  std::mutex m;
  std::condition_variable cv;
  bool done = false;
  {
    std::lock_guard<std::mutex> lock(gTaskLock);
    gTasks.push_back([&] {
      job();
      std::lock_guard<std::mutex> l(m);
      done = true;
      cv.notify_one();
    });
  }
  std::unique_lock<std::mutex> l(m);
  cv.wait(l, [&] { return done; });
}

static string sramFile() { return gSaves + "/game.sav"; }

/** The last save did not fit on the disk: it is tried again, and the player is told once. */
static bool gNotSaved = false;
static std::atomic<bool> gWarnNotSaved{false};

// A little space kept aside for the saves: when the disk is full it is given
// back, and the save still fits. The same as SaveRoom.java and RetrodexEmulator.mm.
static string roomFile() { return gData + "/save-room"; }

static void keepRoom() {
  const size_t size = 2 * 1024 * 1024;
  struct stat st;
  if (!stat(roomFile().c_str(), &st) && size_t(st.st_size) >= size) return;
  std::vector<uint8_t> data;
  // Not zeros: some disks would not give them any space.
  std::mt19937 any{std::random_device{}()};
  data.resize(size);
  for (uint8_t &b : data) b = uint8_t(any());
  if (!writeFile(roomFile(), data.data(), size)) unlink(roomFile().c_str());
}

static bool writeSave(const void *data, size_t size) {
  if (writeFile(sramFile(), data, size)) return true;
  const int why = errno;
  if (unlink(roomFile().c_str())) {
    errno = why;
    return false;
  }
  say("disk full: the space kept aside is used");
  return writeFile(sramFile(), data, size);
}

/** Core thread: mGBA keeps the cartridge save in memory; melonDS DS also writes the file itself. */
static void saveCartridge() {
  size_t size = core.get_memory_size(RETRO_MEMORY_SAVE_RAM);
  const uint8_t *mem = (const uint8_t *)core.get_memory_data(RETRO_MEMORY_SAVE_RAM);
  if (!size || !mem) return;
  std::vector<uint8_t> old;
  bool there = readFile(sramFile(), old);
  if (there && old.size() == size && !memcmp(old.data(), mem, size)) return;
  // Nothing was ever saved: no file, or it would look like a save.
  if (!there && std::all_of(mem, mem + size, [&](uint8_t b) { return b == mem[0]; })) return;
  const bool ok = writeSave(mem, size);
  if (!ok) say("cannot write the save: %s", strerror(errno));
  else keepRoom();
  if (!ok && !gNotSaved) gWarnNotSaved = true;
  gNotSaved = !ok;
}

/** Before a quick state brings back an older save: the current one becomes a safety copy of the app (desktop/src/saves.ts). */
static bool keepCopy() {
  std::vector<uint8_t> data;
  if (gCopies.empty() || !readFile(sramFile(), data) || data.empty()) return true; // nothing to lose
  const auto now = std::chrono::system_clock::now().time_since_epoch();
  const std::filesystem::path dir = std::filesystem::u8path(gCopies);
  std::error_code e;
  std::filesystem::create_directories(dir / "part", e);
  if (!writeFile((dir / "part" / "game.sav").u8string(), data.data(), data.size())) return false;
  std::filesystem::rename(dir / "part", dir / std::to_string(std::chrono::duration_cast<std::chrono::milliseconds>(now).count()), e);
  return !e;
}

// ---- the cheats of the player, in the game's folder (RetrodexCheats.h)

static string gCheatsFile;

static retrodex::Cheats readCheats() {
  std::vector<uint8_t> data;
  readFile(gCheatsFile, data);
  return retrodex::Cheats::parse(string(data.begin(), data.end()));
}

static bool writeCheats(const retrodex::Cheats &cheats) {
  const string text = cheats.text();
  return writeFile(gCheatsFile, text.data(), text.size());
}

/** Core thread. */
static void applyCheats(const retrodex::Cheats &cheats) {
  cheats.apply(core.cheat_reset, core.cheat_set);
  say("cheats on: %d", cheats.on());
}

// A game takes seconds to write its save: a file copied half way through is a
// damaged save. It is whole once the memory has been still for STILL_SECONDS (DS games stop for seconds between its parts)
// of the game (not of the clock: a paused game writes nothing). Games that
// never stop writing are not waited for longer than SAVING_SECONDS.
static const double STILL_SECONDS = 2, STILL_SECONDS_DS = 6, SAVING_SECONDS = 30;
static uint64_t gFrames = 0; // run by the core
static struct {
  std::vector<uint8_t> seen;
  uint64_t changed = 0, since = 0;
  bool writing = false;
} gCartridge;

/** Core thread: is the game writing its save right now? */
static bool cartridgeWriting() {
  auto &c = gCartridge;
  const size_t size = core.get_memory_size(RETRO_MEMORY_SAVE_RAM);
  const uint8_t *mem = (const uint8_t *)core.get_memory_data(RETRO_MEMORY_SAVE_RAM);
  if (!size || !mem) return false;
  if (c.seen.size() != size || memcmp(c.seen.data(), mem, size)) {
    c.seen.assign(mem, mem + size);
    c.changed = gFrames;
    if (!c.writing) c.since = gFrames;
    c.writing = true;
  } else if (gFrames - c.changed >= (gSystem == "nds" ? STILL_SECONDS_DS : STILL_SECONDS) * gFps) {
    c.writing = false;
  }
  return c.writing && gFrames - c.since < SAVING_SECONDS * gFps;
}

/**
 * Core thread, every AUTOSAVE_MS: a save made in the game reaches the disk
 * within seconds, so a computer that goes off does not lose it.
 */
static void watchCartridge() {
  const bool before = gCartridge.writing;
  cartridgeWriting();
  if ((before || gNotSaved) && !gCartridge.writing) saveCartridge();
}

static void runFrame() {
  core.run();
  gFrames++;
}

/** Core thread, when leaving: lets the game finish the save it is writing, as fast as it can. */
static void finishCartridge() {
  const auto limit = std::chrono::steady_clock::now() + std::chrono::seconds(20);
  while (cartridgeWriting() && std::chrono::steady_clock::now() < limit) runFrame();
}

static void loadCartridge() {
  size_t size = core.get_memory_size(RETRO_MEMORY_SAVE_RAM);
  void *mem = core.get_memory_data(RETRO_MEMORY_SAVE_RAM);
  std::vector<uint8_t> data;
  if (!size || !mem) return;
  if (readFile(sramFile(), data) && !data.empty()) memcpy(mem, data.data(), std::min(size, data.size()));
  gCartridge.seen.assign((uint8_t *)mem, (uint8_t *)mem + size);
}

// ---- where the player left: kept when leaving, as on the phone

static string resumeFile() { return gSaves + "/resume.state"; }

/** Newest cartridge save in the game's folder (ours, or the core's own files), without the ones left half written. */
static time_t newestCartridge() {
  time_t newest = 0;
  DIR *dir = opendir(gSaves.c_str());
  if (!dir) return 0;
  auto ends = [](const string &s, const char *with) {
    const size_t n = strlen(with);
    return s.size() >= n && !s.compare(s.size() - n, n, with);
  };
  while (struct dirent *e = readdir(dir)) {
    const string name = e->d_name;
    struct stat st;
    if (name[0] == '.' || ends(name, ".state") || ends(name, ".png") || ends(name, "part")) continue;
    if (stat((gSaves + "/" + name).c_str(), &st) == 0 && S_ISREG(st.st_mode)) newest = std::max(newest, st.st_mtime);
  }
  closedir(dir);
  return newest;
}

// The file ends with a mark of game.sav as it was then: a save made after wins,
// whatever the clock said. The same as ResumePoint.java and RetrodexEmulator.mm.
static const char RESUME_NAME[] = "RDXSAVE1";
static const size_t RESUME_TAIL = 16;

/** FNV-1a of the save of the game; 0 without one. */
static uint64_t saveMark() {
  std::vector<uint8_t> save;
  if (!readFile(sramFile(), save) || save.empty()) return 0;
  uint64_t hash = 0xcbf29ce484222325ull;
  for (uint8_t b : save) hash = (hash ^ b) * 0x100000001b3ull;
  return hash;
}

static bool writeResume(std::vector<uint8_t> data) {
  data.insert(data.end(), RESUME_NAME, RESUME_NAME + 8);
  const uint64_t mark = saveMark();
  for (int shift = 56; shift >= 0; shift -= 8) data.push_back(uint8_t(mark >> shift));
  return writeFile(resumeFile(), data.data(), data.size());
}

static void saveResume() {
  std::vector<uint8_t> data(core.serialize_size());
  const bool ok = !data.empty() && core.serialize(data.data(), data.size()) && writeResume(std::move(data));
  if (!ok) say("resume state not saved");
}

/** Core thread. The resume state counts only if the game did not save after. */
static bool loadResume() {
  const time_t left = fileTime(resumeFile());
  if (!left) return false;
  std::vector<uint8_t> data;
  if (!readFile(resumeFile(), data)) return false;
  const bool marked = data.size() > RESUME_TAIL && !memcmp(&data[data.size() - RESUME_TAIL], RESUME_NAME, 8);
  uint64_t then = 0;
  const uint64_t now = saveMark();
  if (marked) {
    for (size_t i = data.size() - 8; i < data.size(); i++) then = then << 8 | data[i];
    data.resize(data.size() - RESUME_TAIL);
  }
  // Without a mark (files of before) only the dates can tell.
  if (marked && (then || now) ? then != now : left + 5 < newestCartridge()) {
    say("resume state older than the cartridge save: normal start");
    return false;
  }
  const bool ok = core.unserialize(data.data(), data.size());
  // From now on a save made after wins, even if this point is dated tomorrow.
  if (ok && !marked) writeResume(std::move(data));
  say("resume: %s", ok ? "ok" : "failed");
  return ok;
}

// ---- subtitles: the app writes them over this window (desktop/src/subtitles.ts)
// and reads here, as from the preload of the RPG Maker games, the words, where
// the picture is, and the key that changes how they look.

static string gSubs; // the file with the names of the creatures; empty: no subtitles
static std::atomic<bool> gSubsOn{false};

static void tell(const string &line) {
  static std::mutex lock;
  std::lock_guard<std::mutex> guard(lock);
  printf("[Retrodex] subs %s\n", line.c_str());
  fflush(stdout);
}

/** Where the upper screen is in the emulator's picture: the small one is in the middle of its column. */
static SDL_Rect upperScreen(int width, int height) {
  if (gSystem != "nds" || width < 1024) return {0, 0, width, gSystem == "nds" ? height / 2 : height};
  return gVars["melonds_screen_layout1"] == "flipped-largescreen-bottom" ? SDL_Rect{0, 192, 256, 192} : SDL_Rect{256, 0, 768, 576};
}

static void subtitlesThread(const string &rom) {
  const bool ds = gSystem == "nds";
  std::vector<uint8_t> data, code(4);
  std::unique_ptr<retrodex::GbaText> gba;
  std::unique_ptr<retrodex::DsText> nds;
  string names;
  if (ds) {
    FILE *f = fopen(rom.c_str(), "rb");
    const bool ok = f && !fseek(f, 12, SEEK_SET) && fread(code.data(), 1, 4, f) == 4;
    if (f) fclose(f);
    const string game(code.begin(), code.end());
    if (!ok || !retrodex::DsText::reads(game)) return say("subtitles: this game is not read");
    nds = std::make_unique<retrodex::DsText>(game);
    readFile(gSubs, data);
    for (uint8_t c : data)
      if (c == '\n') names += '\x1f';
      else if (c != '\r') names += (char)c;
  } else {
    if (!readFile(rom, data)) return;
    gba = std::make_unique<retrodex::GbaText>(std::move(data));
    for (const auto &name : gba->names()) names += (names.empty() ? "" : "\x1f") + retrodex::utf8(name);
  }
  tell("names " + retrodex::base64(names));
  string last;
  std::vector<uint32_t> picture(retrodex::DsText::WIDE * retrodex::DsText::HIGH);
  while (gSubsOn) {
    std::this_thread::sleep_for(std::chrono::milliseconds(100));
    if (gPaused) continue;
    // The game waits only for the copy: the words are looked for here.
    bool seen = false;
    onCore([&] {
      if (!ds) {
        data.resize(core.serialize_size());
        if (!core.serialize(data.data(), data.size())) data.clear();
        return;
      }
      const uint8_t *memory = (const uint8_t *)core.get_memory_data(RETRO_MEMORY_SYSTEM_RAM);
      if (memory) data.assign(memory, memory + std::min<size_t>(core.get_memory_size(RETRO_MEMORY_SYSTEM_RAM), 0x400000));
      std::lock_guard<std::mutex> lock(gVideoLock);
      const SDL_Rect up = upperScreen(gFrameW, gFrameH);
      if (up.y + up.h > (int)gFrameH || up.x + up.w > (int)gFrameW || gFrame.size() < (size_t)gFrameW * gFrameH) return;
      for (int y = 0; y < 48; y++)
        for (int x = 0; x < 64; x++) picture[y * 64 + x] = gFrame[(size_t)(up.y + (4 * y + 1) * up.h / 192) * gFrameW + up.x + (4 * x + 1) * up.w / 256];
      seen = true;
    });
    if (data.empty()) continue;
    if (ds) {
      nds->look(data.data(), data.size());
      if (seen) nds->seen(picture.data());
    } else gba->look(data.data(), data.size());
    const retrodex::Words &words = ds ? (const retrodex::Words &)*nds : *gba;
    const string now = words.told(), line = now.empty() ? "say" : string("say ") + (words.fight ? "1 " : "0 ") + now;
    if (line != last) tell(last = line);
  }
}

static void coreThread() {
  using clock = std::chrono::steady_clock;
  auto next = clock::now();
  auto report = next, saved = next;
  clock::duration busy{};
  unsigned frames = 0;
  while (gRunning) {
    std::vector<std::function<void()>> tasks;
    {
      std::lock_guard<std::mutex> lock(gTaskLock);
      tasks.swap(gTasks);
    }
    for (auto &t : tasks) t();
    if (gPaused) {
      std::this_thread::sleep_for(std::chrono::milliseconds(5));
      next = report = clock::now();
      busy = {};
      frames = 0;
      continue;
    }
    const auto start = clock::now();
    runFrame();
    busy += clock::now() - start;
    frames++;
    // The clock at the chosen speed, corrected by the sound that waits.
    const double seconds = retrodex::frameSeconds(gFps, gSpeed, gSound, gRingWrite - gRingRead, gRate);
    next += std::chrono::duration_cast<clock::duration>(std::chrono::duration<double>(seconds));
    auto now = clock::now();
    if (next > now) {
      // The system wakes up late by a millisecond or so: the last part is waited here.
      auto nap = next - now - std::chrono::milliseconds(2);
      if (nap > clock::duration::zero()) std::this_thread::sleep_for(nap);
      while (clock::now() < next) std::this_thread::yield();
    } else if (now - next > std::chrono::milliseconds(100)) {
      next = now; // too slow to keep up: do not try to catch up
    }
    if (now - report > std::chrono::seconds(5)) {
      // How much of its time the emulator needs: near 100% this computer is too slow.
      const double time = std::chrono::duration<double>(now - report).count();
      say("fps=%.1f speed=%dx busy=%.0f%%", frames / time, (int)gSpeed, 100 * std::chrono::duration<double>(busy).count() / time);
      busy = {};
      report = now;
      frames = 0;
    }
    if (now - saved > std::chrono::milliseconds(AUTOSAVE_MS)) {
      saved = now;
      watchCartridge();
    }
  }
}

static bool loadCore(string &error) {
  char *base = SDL_GetBasePath();
  string dir = base ? base : "./";
  SDL_free(base);
#ifdef __APPLE__
  dir += "../Frameworks/";
  const char *ext = ".dylib";
#elif defined(_WIN32)
  const char *ext = ".dll";
#else
  const char *ext = ".so";
#endif
  const string file = dir + (gSystem == "nds" ? "melondsds_libretro" : "mgba_libretro") + ext;
  core.lib = SDL_LoadObject(file.c_str());
  if (!core.lib) {
    error = SDL_GetError();
    return false;
  }
#define X(ret, name, args) \
  core.name = (ret(*) args)SDL_LoadFunction(core.lib, "retro_" #name); \
  if (!core.name) { \
    error = "retro_" #name " is missing"; \
    return false; \
  }
  CORE_FUNCTIONS(X)
#undef X
  return true;
}

/**
 * melonDS' fast translator (JIT) halves the work of the big games, which are
 * too slow without it on a common laptop. It gets homebrew wrong on computers'
 * chips though (our own engine/ios/test/handheld/ds stays black or crashes), so
 * that runs without. And if a game crashes with it, the next start goes
 * without; if it then happens again, that game never uses it any more.
 * The file says how the last start went; a clean exit removes it.
 */
static bool gTranslator = false;
static string translatorFile() { return gSaves + "/translator.txt"; }

static bool useTranslator(const string &rom) {
  char code[4] = {};
  FILE *f = fopen(rom.c_str(), "rb");
  const bool read = f && !fseek(f, 0x0C, SEEK_SET) && fread(code, 1, 4, f) == 4;
  if (f) fclose(f);
  if (!read || !memcmp(code, "####", 4) || !code[0]) return false;

  std::vector<uint8_t> data;
  readFile(translatorFile(), data);
  const string last(data.begin(), data.end());
  auto note = [](const string &now) { writeFile(translatorFile(), (const uint8_t *)now.data(), now.size()); };
  if (last == "off") return false;
  if (last == "running") {
    note("retry");
    say("the last start did not end well: this one goes without the translator");
    return false;
  }
  if (last == "running again") {
    note("off");
    say("two starts did not end well: no translator for this game any more");
    return false;
  }
  note(last == "retry" ? "running again" : "running");
  gTranslator = true;
  return true;
}

static bool startGame(const string &rom, string &error) {
  if (!loadCore(error)) return false;
  if (gSystem == "nds") {
    gVars = {
        {"melonds_touch_mode", "touch"},
        {"melonds_show_cursor", "disabled"},
        {"melonds_number_of_screen_layouts", "1"},
        {"melonds_screen_layout1", "top-bottom"},
        {"melonds_hybrid_ratio", "3"},
        {"melonds_hybrid_small_screen", "one"},
        {"melonds_screen_gap", "0"},
        {"melonds_show_current_layout", "disabled"},
        {"melonds_show_bios_warnings", "disabled"},
        {"melonds_show_unsupported_features", "disabled"},
        // Only for homebrew and DSi software, and slow to create.
        {"melonds_homebrew_sdcard", "disabled"},
        {"melonds_dsi_sdcard", "disabled"},
        // The console's clock is the computer's: going on from a saved point brought back the time of then.
        {"melonds_start_time_mode", "sync"},
        {"melonds_render_mode", "software"},
        {"melonds_threaded_renderer", "enabled"},
        {"melonds_jit_enable", useTranslator(rom) ? "enabled" : "disabled"},
    };
  } else {
    gVars = {{"mgba_allow_opposing_directions", "no"}};
  }
  // For trials: "key=value;key=value".
  if (const char *more = SDL_getenv("RETRODEX_CORE_OPTIONS")) {
    const string all = more;
    for (size_t at = 0; at < all.size();) {
      const size_t end = std::min(all.find(';', at), all.size()), is = all.find('=', at);
      if (is < end) gVars[all.substr(at, is - at)] = all.substr(is + 1, end - is - 1);
      at = end + 1;
    }
  }
  core.set_environment(environment);
  core.set_video_refresh(videoRefresh);
  core.set_audio_sample(audioSample);
  core.set_audio_sample_batch(audioBatch);
  core.set_input_poll(inputPoll);
  core.set_input_state(inputState);
  core.init();

  struct retro_system_info info = {};
  core.get_system_info(&info);
  struct retro_game_info game = {};
  game.path = rom.c_str();
  if (!info.need_fullpath) {
    // Mapped, not read: a DS game can be 512 MB.
    int fd = open(rom.c_str(), O_RDONLY);
    struct stat st;
    if (fd >= 0 && fstat(fd, &st) == 0 && st.st_size > 0) {
      void *m = mmap(nullptr, (size_t)st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
      if (m != MAP_FAILED) {
        game.data = m;
        game.size = (size_t)st.st_size;
      }
    }
    if (!game.data) {
      error = "cannot read the ROM";
      return false;
    }
  }
  const bool loaded = core.load_game(&game);
  // The emulators keep their own copy: this one would only take memory.
  if (game.data) munmap(const_cast<void *>(game.data), game.size);
  if (!loaded) {
    error = "the emulator refused the ROM";
    return false;
  }
  core.set_controller_port_device(0, RETRO_DEVICE_JOYPAD);
  struct retro_system_av_info av = {};
  core.get_system_av_info(&av);
  if (av.timing.fps > 1) gFps = av.timing.fps;
  if (av.timing.sample_rate > 1000) gRate = av.timing.sample_rate;
  gFrameW = av.geometry.base_width;
  gFrameH = av.geometry.base_height;
  loadCartridge();
  say("%s %s, %ux%u, %.2f fps, sound %.0f Hz", info.library_name, info.library_version, gFrameW, gFrameH, (double)gFps, gRate);
  return true;
}

// ---------------------------------------------------------------- texts

static const char *t(const char *key) {
  static const std::map<string, std::array<const char *, 4>> texts = {
      // it, en, es, fr: the same words as on the phone.
      {"continue", {"Continua", "Continue", "Continuar", "Continuer"}},
      {"save", {"Salva stato", "Save state", "Guardar estado", "Sauvegarder l’état"}},
      {"load", {"Carica stato", "Load state", "Cargar estado", "Charger un état"}},
      {"swap", {"Scambia schermi", "Swap screens", "Intercambiar pantallas", "Inverser les écrans"}},
      {"speed", {"Velocità: %dx", "Speed: %dx", "Velocidad: %dx", "Vitesse : %dx"}},
      {"speedKey", {"Velocità 1x, 2x, 3x", "Speed 1x, 2x, 3x", "Velocidad 1x, 2x, 3x", "Vitesse 1x, 2x, 3x"}},
      {"keys", {"Comandi", "Controls", "Controles", "Commandes"}},
      {"F11", {"F11", "F11", "F11", "F11"}},
      {"altEnter", {"Alt + Invio", "Alt + Enter", "Alt + Intro", "Alt + Entrée"}},
      {"full", {"Schermo intero", "Full screen", "Pantalla completa", "Plein écran"}},
      {"play", {"Gioca", "Play", "Jugar", "Jouer"}},
      {"library", {"Torna alla libreria", "Back to library", "Volver a la biblioteca", "Retour à la bibliothèque"}},
      {"saved", {"Stato salvato nello slot %d", "State saved in slot %d", "Estado guardado en la ranura %d", "État sauvegardé dans l’emplacement %d"}},
      {"loaded", {"Caricato lo slot %d", "Slot %d loaded", "Ranura %d cargada", "Emplacement %d chargé"}},
      {"none", {"Nessuno stato salvato", "No saved state yet", "Aún no hay estados guardados", "Aucun état sauvegardé"}},
      {"error", {"Impossibile salvare o caricare la partita", "Could not save or load the game state", "No se pudo guardar ni cargar la partida", "Impossible de sauvegarder ou de charger la partie"}},
      {"saveTitle", {"Salva in quale slot?", "Save in which slot?", "¿En qué ranura guardar?", "Sauvegarder dans quel emplacement ?"}},
      {"loadTitle", {"Carica quale slot?", "Load which slot?", "¿Qué ranura cargar?", "Charger quel emplacement ?"}},
      {"slot", {"Slot %d", "Slot %d", "Ranura %d", "Emplacement %d"}},
      {"empty", {"Vuoto", "Empty", "Vacía", "Vide"}},
      {"today", {"oggi", "today", "hoy", "aujourd’hui"}},
      {"replaceTitle", {"Sostituire lo slot %d?", "Replace slot %d?", "¿Reemplazar la ranura %d?", "Remplacer l’emplacement %d ?"}},
      {"replace", {"Sostituisci", "Replace", "Reemplazar", "Remplacer"}},
      {"cheats", {"Cheat (accesi: %d)", "Cheats (on: %d)", "Trucos (activos: %d)", "Cheats (activés : %d)"}},
      {"cheatsNo", {"Cheat", "Cheats", "Trucos", "Cheats"}},
      {"cheatsNone1", {"Nessun cheat. Per aggiungerne uno torna alla Libreria:", "No cheats. To add one go back to the Library:", "Ningún truco. Para añadir uno vuelve a la Biblioteca:", "Aucun cheat. Pour en ajouter un, retourne à la Bibliothèque :"}},
      {"cheatsNone2", {"⋯ sul gioco, poi Cheat. La partita riprende da qui.", "⋯ on the game, then Cheats. You go on from here.", "⋯ en el juego y luego Trucos. Sigues desde aquí.", "⋯ sur le jeu, puis Cheats. Tu reprendras d’ici."}},
      {"cheatsOn", {"Cheat accesi: %d", "Cheats on: %d", "Trucos activos: %d", "Cheats activés : %d"}},
      {"cheatOn", {"Acceso", "On", "Activo", "Activé"}},
      {"cheatOff", {"Spento", "Off", "Apagado", "Désactivé"}},
      {"cheatsNote", {"Per aggiungerne torna alla Libreria: il gioco riprende da qui", "To add more go back to the Library: the game goes on from here", "Para añadir más vuelve a la Biblioteca: el juego sigue desde aquí", "Pour en ajouter, retourne à la Bibliothèque : le jeu reprendra d’ici"}},
      {"cheatsWarnTitle", {"Prima di accendere", "Before you turn it on", "Antes de activarlo", "Avant de l’activer"}},
      {"cheatsWarn1", {"Un cheat cambia il gioco: un codice sbagliato può rovinarlo.", "A cheat changes the game: a wrong code can ruin it.", "Un truco cambia el juego: un código equivocado puede estropearlo.", "Un cheat modifie le jeu : un mauvais code peut l’abîmer."}},
      {"cheatsWarn2", {"Retrodex fa ora una copia del salvataggio, in «Copie di sicurezza».", "Retrodex now makes a copy of your save, in “Safety copies”.", "Retrodex hace ahora una copia de la partida, en «Copias de seguridad».", "Retrodex fait maintenant une copie de la sauvegarde, dans « Copies de sécurité »."}},
      {"cheatsWarn3", {"I codici del gioco originale possono non andare su una hack.", "Codes for the original game may not work on a hack.", "Los códigos del juego original pueden no funcionar en un hack.", "Les codes du jeu original peuvent ne pas marcher sur un hack."}},
      {"cheatsWarnGo", {"Fai la copia e accendi", "Make the copy and turn it on", "Hacer la copia y activarlo", "Faire la copie et l’activer"}},
      {"cheatError", {"Cheat non cambiato: disco pieno?", "Cheat not changed: is the disk full?", "Truco sin cambiar: ¿disco lleno?", "Cheat non modifié : disque plein ?"}},
      // The same words as in the Settings (settings.filter…).
      {"filter", {"Filtro", "Filter", "Filtro", "Filtre"}},
      {"filter-none", {"Nessuno", "None", "Ninguno", "Aucun"}},
      {"filter-smooth", {"Morbido (xBRZ)", "Smooth (xBRZ)", "Suave (xBRZ)", "Doux (xBRZ)"}},
      {"filter-lcd", {"LCD", "LCD", "LCD", "LCD"}},
      {"filter-crt", {"CRT", "CRT", "CRT", "CRT"}},
      {"note-none", {"L’immagine del gioco, così com’è", "The game’s picture, just as it is", "La imagen del juego, tal como es", "L’image du jeu, telle quelle"}},
      {"note-smooth", {"Arrotonda le scalette, come un disegno", "Rounds the jagged edges, like a drawing", "Redondea los bordes, como un dibujo", "Arrondit les contours, comme un dessin"}},
      {"note-lcd", {"La griglia di una console portatile", "The grid of a handheld console", "La rejilla de una consola portátil", "La grille d’une console portable"}},
      {"note-crt", {"Le righe di una vecchia TV", "The lines of an old TV", "Las líneas de una tele antigua", "Les lignes d’une vieille télé"}},
      {"cancel", {"Annulla", "Cancel", "Cancelar", "Annuler"}},
      {"restart", {"Riavvia il gioco", "Restart the game", "Reiniciar el juego", "Redémarrer le jeu"}},
      {"restartTitle", {"Riavviare il gioco?", "Restart the game?", "¿Reiniciar el juego?", "Redémarrer le jeu ?"}},
      {"restartBody", {"Riparte dal titolo, come spegnere e riaccendere la console", "Back to the title screen, like turning the console off and on", "Vuelve al título, como apagar y encender la consola", "Retour à l’écran titre, comme éteindre et rallumer la console"}},
      {"restartBody2", {"Il salvataggio fatto nel gioco e gli slot restano", "Your in-game save and the slots stay", "Tu partida guardada y las ranuras se quedan", "Ta sauvegarde du jeu et les emplacements restent"}},
      {"quickSave", {"Salva stato rapido", "Save quick state", "Guardar estado rápido", "Sauvegarder l’état rapide"}},
      {"quickLoad", {"Carica stato rapido", "Load quick state", "Cargar estado rápido", "Charger l’état rapide"}},
      {"quickSaved", {"Stato rapido salvato. F8 lo ricarica", "Quick state saved. F8 loads it", "Estado rápido guardado. F8 lo carga", "État rapide sauvegardé. F8 le charge"}},
      {"quickLoaded", {"Stato rapido caricato", "Quick state loaded", "Estado rápido cargado", "État rapide chargé"}},
      {"quickNone", {"Nessuno stato rapido: premi prima F5", "No quick state yet: press F5 first", "Aún no hay estado rápido: pulsa antes F5", "Pas encore d’état rapide : appuie d’abord sur F5"}},
      {"slotQuick", {"Rapido", "Quick", "Rápido", "Rapide"}},
      {"slotQuickBefore", {"Rapido −%d", "Quick −%d", "Rápido −%d", "Rapide −%d"}},
      {"undoLoad", {"Annulla l’ultimo caricamento", "Undo the last load", "Deshacer la última carga", "Annuler le dernier chargement"}},
      {"loadUndone", {"Sei tornato a prima del caricamento", "Back to before the load", "Has vuelto a antes de la carga", "Tu es revenu à avant le chargement"}},
      {"resumed", {"Ripreso da dove eri. Esc: menu e comandi", "Back where you left off. Esc: menu and controls", "Has vuelto a donde lo dejaste. Esc: menú", "De retour là où tu étais. Échap : menu"}},
      {"resumedPad", {"Ripreso da dove eri. Levetta destra premuta: menu", "Back where you left off. Click the right stick: menu", "Has vuelto a donde lo dejaste. Pulsa el stick derecho: menú", "De retour là où tu étais. Clic du stick droit : menu"}},
      {"finishing", {"Finisco di salvare la partita…", "Finishing your save…", "Terminando de guardar la partida…", "Fin de la sauvegarde en cours…"}},
      {"notWritten", {"Salvataggio non scritto: disco pieno?", "Save not written: is the disk full?", "Partida no guardada: ¿disco lleno?", "Sauvegarde non écrite : disque plein ?"}},
      {"notSaved", {"Disco pieno: il salvataggio non è scritto. Libera spazio prima di uscire.", "Disk full: your save is not written. Free some space before you leave.", "Disco lleno: la partida no está guardada. Libera espacio antes de salir.", "Disque plein : sauvegarde non écrite. Libère de la place avant de quitter."}},
      {"fullTitle", {"Il salvataggio non è ancora scritto", "Your save is not written yet", "La partida aún no está guardada", "Ta sauvegarde n’est pas encore écrite"}},
      {"fullBody", {"Il disco è pieno. Lascia aperta questa finestra, elimina qualcosa dal computer, poi premi Riprova.", "The disk is full. Leave this window open, delete something from the computer, then press Try again.", "El disco está lleno. Deja abierta esta ventana, elimina algo del ordenador y pulsa Reintentar.", "Le disque est plein. Laisse cette fenêtre ouverte, supprime quelque chose de l’ordinateur, puis appuie sur Réessayer."}},
      {"fullAgain", {"Riprova", "Try again", "Reintentar", "Réessayer"}},
      {"fullLeave", {"Esci senza salvare", "Leave without saving", "Salir sin guardar", "Quitter sans sauvegarder"}},
      {"back", {"Indietro", "Back", "Atrás", "Retour"}},
      // The same words as the RPG menu and the Library (report_problem, report_saved).
      {"report", {"Segnala un problema", "Report a problem", "Informar de un problema", "Signaler un problème"}},
      {"reported", {"Segnalazione salvata: verrà inviata quando torni alla Libreria.", "Report saved: it will be sent when you go back to the Library.", "Informe guardado: se enviará cuando vuelvas a la Biblioteca.", "Signalement enregistré : il sera envoyé quand tu reviendras à la Bibliothèque."}},
      {"hint", {"Esc: menu e comandi", "Esc: menu and controls", "Esc: menú y controles", "Échap : menu et commandes"}},
      {"hintPad", {"Levetta destra premuta: menu e comandi", "Click the right stick: menu and controls", "Pulsa el stick derecho: menú y controles", "Clic du stick droit : menu et commandes"}},
      {"stick", {"Croce o levetta sinistra", "D-pad or left stick", "Cruceta o stick izquierdo", "Croix ou stick gauche"}},
      {"stickL", {"Levetta sin. (L3)", "Left stick (L3)", "Stick izq. (L3)", "Stick gauche (L3)"}},
      {"stickR", {"Levetta destra (R3)", "Right stick (R3)", "Stick der. (R3)", "Stick droit (R3)"}},
      {"move", {"Muoviti", "Move", "Moverse", "Se déplacer"}},
      {"arrows", {"Frecce", "Arrow keys", "Flechas", "Flèches"}},
      {"a", {"C o Invio", "C or Enter", "C o Intro", "C ou Entrée"}},
      {"space", {"Spazio", "Space", "Espacio", "Espace"}},
      {"touch", {"Schermo touch", "Touch screen", "Pantalla táctil", "Écran tactile"}},
      {"mouse", {"Mouse", "Mouse", "Ratón", "Souris"}},
      {"button", {"Tasto", "Button", "Botón", "Bouton"}},
      {"smaller", {"piccolo", "smaller", "pequeño", "petit"}},
      {"close", {"chiudi", "close", "cerrar", "fermer"}},
      {"swapKey", {"Scambia schermi", "Swap screens", "Cambiar pantallas", "Inverser"}},
  };
  const int lang = gLang == "it" ? 0 : gLang == "es" ? 2 : gLang == "fr" ? 3 : 1;
  auto it = texts.find(key);
  return it == texts.end() ? key : it->second[lang];
}

static string t(const char *key, int n) {
  char text[200];
  snprintf(text, sizeof text, t(key), n);
  return text;
}

// ---------------------------------------------------------------- the window

struct Slot {
  time_t time = 0;
  SDL_Texture *picture = nullptr;
  int w = 0, h = 0;
};

class Window {
 public:
  bool open(bool resumed);
  void showKeys();
  void loop();
  void close();
  /** Leaving takes a moment (saves, antivirus): the window does not stay there. */
  void hide() { SDL_HideWindow(window); }
  /** Leaving now would lose the last save: the player can make room first (true: try again). */
  bool askAgain();
  /** Stays open, with a line that says why, until [done]. */
  void finish(const std::atomic<bool> &done);

 private:
  enum class Page { None, Main, Keys, Save, Load, Replace, Restart, Cheats, CheatsWarn, Filter };
  /** The keys over the game, which goes on: what each does, or only which button it is. */
  enum class Panel { None, Full, Small };
  struct Key {
    string what, key;
    uint32_t bits = 0; // the console's buttons that light its row
    string badge;      // the console's button, when it is just one
  };
  struct Item {
    string text;
    std::function<void()> action;
    bool on = true;
    int slot = 0;
    bool lastOfRow = false; // a card: the next one starts a row
    SDL_Rect box = {0, 0, 0, 0};
    string value = ""; // a cheat: whether it is on, at the end of its row
  };

  SDL_Window *window = nullptr;
  SDL_Renderer *renderer = nullptr;
  SDL_Texture *frame = nullptr, *sharp = nullptr;
  int frameW = 0, frameH = 0, sharpW = 0, sharpH = 0;
  int w = 0, h = 0;
  SDL_Rect game = {0, 0, 0, 0};
  retrodex::Filter filter = retrodex::Filter::None;
  /** With a filter each screen of the game is worked out on its own, at the console's size. */
  struct Part {
    SDL_Rect from; // in the emulator's picture
    int step;      // how many times bigger the emulator already made it
    SDL_Rect at = {0, 0, 0, 0};
    retrodex::FilteredPicture picture;
    std::vector<uint32_t> pixels;
    SDL_Texture *texture = nullptr;
    int w = 0, h = 0;
  };
  std::vector<Part> parts;
  bool partsOld = true;
  SDL_GameController *pad = nullptr;
  Ui ui;
  bool quit = false, swapped = false;
  string layout = "top-bottom";
  Page page = Page::None;
  Panel panel = Panel::None;
  SDL_Rect panelBox = {0, 0, 0, 0}; // the panel, or the reminder of F1 in its place
  Uint32 remindUntil = 0;
  bool keysOnly = false; // the page of the keys opened over the game, not from the menu
  int chosen = 0, replacing = 0;
  std::vector<Item> items;
  Slot slots[SLOTS + QUICKS + 1];
  bool canUndoLoad = false; // before-load.state is of this run
  string toast, toastNext;
  Uint32 toastUntil = 0;
  retrodex::Cheats cheats;
  int cheatWanted = 0;     // the one that waits behind the warning
  int firstShown = 0;      // where a list longer than the window starts
  int stickX = 0, stickY = 0;

  // A script instead of a player, for the automatic trials: "wait 60;key c;shot a.png;quit".
  std::vector<string> script;
  size_t step = 0;
  int waiting = 0;

  bool ds() const { return gSystem == "nds"; }
  void events();
  void press(SDL_Keysym key, bool down);
  void openPad();
  void padButton(int button, bool down);
  void menuMove(int by);
  void menuPick();
  void menuBack();
  void show(Page p);
  void place();
  void draw();
  void drawMenu();
  std::vector<Key> keyRows();
  void nextPanel();
  void drawPanel();
  void remind(Uint32 ms) { remindUntil = SDL_GetTicks() + ms; }
  void pointer(int x, int y, bool down);
  void setLayout();
  void fullscreen();
  void changeSpeed();
  void turnCheat(int index);
  void pickFilter(retrodex::Filter f);
  void placeParts();
  void drawParts();
  string filterTitle() const { return string(t("filter")) + ": " + t((string("filter-") + retrodex::filterName(filter)).c_str()); }
  string cheatsTitle() const { return cheats.on() ? t("cheats", cheats.on()) : string(t("cheatsNo")); }
  void report();
  void say(const string &text, Uint32 ms = 2500) {
    toast = text;
    toastNext.clear();
    toastUntil = SDL_GetTicks() + ms;
  }
  string stateFile(int slot) const {
    if (slot >= QUICK) return gSaves + "/rapid-" + std::to_string(slot - SLOTS) + ".state";
    return gSaves + (slot == 1 ? "/quick.state" : "/state-" + std::to_string(slot) + ".state");
  }
  string pictureFile(int slot) const {
    return gSaves + (slot >= QUICK ? "/rapid-" + std::to_string(slot - SLOTS) : "/state-" + std::to_string(slot)) + ".png";
  }
  /** The moment before the last state was loaded, to go back to after a wrong press. Only of this run of the game. */
  string beforeLoadFile() const { return gSaves + "/before-load.state"; }
  string slotName(int slot) const { return slot == QUICK ? string(t("slotQuick")) : slot > QUICK ? t("slotQuickBefore", slot - QUICK) : t("slot", slot); }
  void readSlots();
  void saveState(int slot);
  void loadState(int slot);
  void loadFrom(const string &file, const string &done, bool undo = false);
  string when(time_t time) const;
  bool shot(const string &file);
  void runScript();
  string subsAt;
  void tellPlace();
  string settings() const { return gData + "/window.txt"; }
  /** The app's Settings write it too (desktop/src/engine.ts). */
  string filterFile() const { return gData + "/filter.txt"; }
};

bool Window::askAgain() {
  if (getenv("RETRODEX_HANDHELD_SCRIPT")) return false; // nobody is there to answer
  const SDL_MessageBoxButtonData buttons[] = {{0, 0, t("fullLeave")},
                                              {SDL_MESSAGEBOX_BUTTON_RETURNKEY_DEFAULT, 1, t("fullAgain")}};
  const SDL_MessageBoxData box = {SDL_MESSAGEBOX_WARNING, nullptr, t("fullTitle"), t("fullBody"), 2, buttons, nullptr};
  int answer = 0;
  return SDL_ShowMessageBox(&box, &answer) == 0 && answer == 1;
}

bool Window::open(bool resumed) {
  cheats = readCheats();
  SDL_SetHint(SDL_HINT_RENDER_SCALE_QUALITY, "nearest");
  SDL_SetHint(SDL_HINT_VIDEO_ALLOW_SCREENSAVER, "0");
  SDL_SetHint(SDL_HINT_WINDOWS_DPI_AWARENESS, "permonitorv2");
  SDL_SetHint(SDL_HINT_MAC_CTRL_CLICK_EMULATE_RIGHT_CLICK, "0");
  if (SDL_Init(SDL_INIT_VIDEO | SDL_INIT_GAMECONTROLLER) != 0) return false;

  SDL_Rect room = {0, 0, 1280, 720};
  SDL_GetDisplayUsableBounds(0, &room);
  room.h -= 40; // the title bar
  int scale = std::max(1, std::min(room.w * 85 / 100 / (int)gFrameW, room.h * 90 / 100 / (int)gFrameH));
  int ww = gFrameW * scale, wh = gFrameH * scale, full = 0;
  std::vector<uint8_t> saved;
  if (readFile(filterFile(), saved)) filter = retrodex::filterNamed(string(saved.begin(), std::find(saved.begin(), saved.end(), '\n')));
  if (filter != retrodex::Filter::None) ::say("filter %s", retrodex::filterName(filter));
  if (readFile(settings(), saved)) {
    saved.push_back(0);
    int a = 0, b = 0;
    char system[8] = "";
    if (sscanf((const char *)saved.data(), "%7s %d %d %d", system, &full, &a, &b) == 4 && ds() == !strcmp(system, "nds") &&
        a >= 200 && b >= 150 && a <= room.w && b <= room.h) {
      ww = a;
      wh = b;
    }
  }
  window = SDL_CreateWindow(gTitle.c_str(), SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED, ww, wh,
                            SDL_WINDOW_RESIZABLE | SDL_WINDOW_ALLOW_HIGHDPI | (full ? SDL_WINDOW_FULLSCREEN_DESKTOP : 0));
  if (!window) return false;
  SDL_SetWindowMinimumSize(window, gFrameW, gFrameH);
  renderer = SDL_CreateRenderer(window, -1, SDL_RENDERER_ACCELERATED | SDL_RENDERER_PRESENTVSYNC);
  if (!renderer) renderer = SDL_CreateRenderer(window, -1, SDL_RENDERER_SOFTWARE);
  if (!renderer) return false;
  SDL_SetRenderDrawBlendMode(renderer, SDL_BLENDMODE_BLEND);
  char *base = SDL_GetBasePath();
  bool fonts = ui.open(renderer, base ? base : "./");
  SDL_free(base);
  if (!fonts) {
    SDL_SetError("the font is missing");
    return false;
  }
  SDL_RaiseWindow(window);
  SDL_StopTextInput();
  if (const char *s = SDL_getenv("RETRODEX_HANDHELD_SCRIPT")) {
    string all = s;
    for (size_t at = 0; at <= all.size();) {
      size_t end = std::min(all.find(';', at), all.size());
      script.push_back(all.substr(at, end - at));
      at = end + 1;
    }
  }
  openPad();
  const string hint = t(pad ? (resumed ? "resumedPad" : "hintPad") : (resumed ? "resumed" : "hint"));
  // First of all why the game is not as it was made.
  if (cheats.on()) {
    say(t("cheatsOn", cheats.on()), 3000);
    toastNext = hint;
  } else say(hint, 5000);
  remind(6000);
  return true;
}

void Window::close() {
  int full = (SDL_GetWindowFlags(window) & SDL_WINDOW_FULLSCREEN_DESKTOP) == SDL_WINDOW_FULLSCREEN_DESKTOP;
  int ww, wh;
  SDL_GetWindowSize(window, &ww, &wh);
  if (full) ww = wh = 0;
  const string text = (ds() ? "nds " : "gba ") + std::to_string(full) + " " + std::to_string(ww) + " " + std::to_string(wh) + "\n";
  writeFile(settings(), text.data(), text.size());
  if (pad) SDL_GameControllerClose(pad);
  SDL_DestroyRenderer(renderer);
  SDL_DestroyWindow(window);
}

/** The size decides, as on the phone: one screen above the other, or a big one with the other at its side. */
void Window::setLayout() {
  if (!ds()) return;
  string now = w * 10 < h * 11 ? "top-bottom" : swapped ? "flipped-largescreen-bottom" : "flipped-largescreen-top";
  if (now == layout) return;
  layout = now;
  onCore([&] {
    gVars["melonds_screen_layout1"] = now;
    gVarsChanged = true;
  });
}

void Window::fullscreen() {
  bool full = (SDL_GetWindowFlags(window) & SDL_WINDOW_FULLSCREEN_DESKTOP) == SDL_WINDOW_FULLSCREEN_DESKTOP;
  SDL_SetWindowFullscreen(window, full ? 0 : SDL_WINDOW_FULLSCREEN_DESKTOP);
}

void Window::changeSpeed() {
  gSpeed = retrodex::nextSpeed(gSpeed);
  say(t("speed", gSpeed));
}

/** Where the game goes, and its picture on the graphics card. */
void Window::place() {
  SDL_GetRendererOutputSize(renderer, &w, &h);
  setLayout();
  std::lock_guard<std::mutex> lock(gVideoLock);
  if (!gFrameW || !gFrameH) return;
  if (gFrameNew && !gFrame.empty()) {
    if (!frame || frameW != (int)gFrameW || frameH != (int)gFrameH) {
      if (frame) SDL_DestroyTexture(frame);
      frameW = gFrameW;
      frameH = gFrameH;
      frame = SDL_CreateTexture(renderer, SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_STREAMING, frameW, frameH);
      SDL_SetTextureBlendMode(frame, SDL_BLENDMODE_NONE);
    }
    SDL_UpdateTexture(frame, nullptr, gFrame.data(), frameW * 4);
    gFrameNew = false;
    partsOld = true;
  }
  if (!frameW) return;
  double scale = std::min((double)w / frameW, (double)h / frameH);
  game.w = (int)(frameW * scale + 0.5);
  game.h = (int)(frameH * scale + 0.5);
  game.x = (w - game.w) / 2;
  game.y = (h - game.h) / 2;
  if (filter != retrodex::Filter::None) placeParts();
}

/** For the subtitles: where the upper screen is on the monitor, its size, and whether it is in front. */
void Window::tellPlace() {
  if (!gSubsOn || !frameW) return;
  const SDL_Rect up = upperScreen(frameW, frameH);
  int x = 0, y = 0, ww = 0, wh = 0;
  SDL_GetWindowPosition(window, &x, &y);
  SDL_GetWindowSize(window, &ww, &wh);
  // On a Mac the window is measured in points, the picture in pixels.
  auto across = [&](double v) { return (int)((game.x + v * game.w / frameW) * ww / std::max(1, w) + 0.5); };
  auto down = [&](double v) { return (int)((game.y + v * game.h / frameH) * wh / std::max(1, h) + 0.5); };
  const int left = across(up.x), top = down(up.y);
  char line[128];
  snprintf(line, sizeof line, "at %d %d %d %d %d %d %d", x + left, y + top, across(up.x + up.w) - left, down(up.y + up.h) - top, ds() ? 256 : 240, ds() ? 192 : 160,
           (SDL_GetWindowFlags(window) & SDL_WINDOW_INPUT_FOCUS) && page == Page::None ? 1 : 0);
  if (subsAt != line) tell(subsAt = line);
}

/** The screens in the emulator's picture, and where they go. The caller holds gVideoLock. */
void Window::placeParts() {
  std::vector<std::pair<SDL_Rect, int>> want;
  if (ds() && frameW == 256 && frameH == 384) want = {{{0, 0, 256, 192}, 1}, {{0, 192, 256, 192}, 1}};
  // The big screen is three times the small one, which has its column at the left.
  else if (ds() && frameW == 1024 && frameH == 576) want = {{{0, 0, 256, 576}, 1}, {{256, 0, 768, 576}, 3}};
  else want = {{{0, 0, frameW, frameH}, 1}};
  bool same = want.size() == parts.size();
  for (size_t i = 0; same && i < want.size(); i++) same = SDL_RectEquals(&want[i].first, &parts[i].from);
  if (!same) {
    for (Part &p : parts)
      if (p.texture) SDL_DestroyTexture(p.texture);
    parts.clear();
    for (auto &[from, step] : want) {
      parts.emplace_back();
      parts.back().from = from;
      parts.back().step = step;
    }
  }
  auto across = [&](int x) { return game.x + (int)((double)x * game.w / frameW + 0.5); };
  auto down = [&](int y) { return game.y + (int)((double)y * game.h / frameH + 0.5); };
  for (Part &p : parts) {
    const SDL_Rect at = {across(p.from.x), down(p.from.y), across(p.from.x + p.from.w) - across(p.from.x), down(p.from.y + p.from.h) - down(p.from.y)};
    if (!SDL_RectEquals(&at, &p.at)) partsOld = true;
    p.at = at;
  }
  if (!partsOld) return;
  partsOld = false;
  if (gFrame.size() < (size_t)frameW * frameH || (int)gFrameW != frameW || (int)gFrameH != frameH) return;
  for (Part &p : parts) {
    const int pw = p.from.w / p.step, ph = p.from.h / p.step;
    const int k = retrodex::filterScale(filter, pw, p.at.w, 6);
    if (!p.picture.take(filter, gFrame.data() + (size_t)p.from.y * frameW + p.from.x, pw, ph, frameW, p.step, k)) continue;
    const int tw = p.picture.width(), th = p.picture.height(), from = p.picture.from(), rows = p.picture.to() - from;
    p.pixels.resize((size_t)tw * th);
    p.picture.draw(p.pixels.data(), from, from + rows);
    if (!p.texture || p.w != tw || p.h != th) {
      if (p.texture) SDL_DestroyTexture(p.texture);
      p.texture = SDL_CreateTexture(renderer, SDL_PIXELFORMAT_RGB888, SDL_TEXTUREACCESS_STATIC, p.w = tw, p.h = th);
      SDL_SetTextureScaleMode(p.texture, SDL_ScaleModeLinear);
      SDL_SetTextureBlendMode(p.texture, SDL_BLENDMODE_NONE);
    }
    const SDL_Rect changed = {0, from * k, tw, rows * k};
    SDL_UpdateTexture(p.texture, &changed, p.pixels.data() + (size_t)from * k * tw, tw * 4);
  }
}

void Window::drawParts() {
  SDL_RenderClear(renderer);
  for (Part &p : parts)
    if (p.texture) SDL_RenderCopy(renderer, p.texture, nullptr, &p.at);
}

/** Seen at once behind the page, which stays. */
void Window::pickFilter(retrodex::Filter f) {
  filter = f;
  partsOld = true;
  const string name = retrodex::filterName(f);
  writeFile(filterFile(), name.data(), name.size());
  ::say("filter %s", name.c_str());
  const int at = chosen;
  show(Page::Filter);
  chosen = at;
}

void Window::draw() {
  if (gWarnNotSaved.exchange(false)) say(t("notWritten"), 10000);
  SDL_SetRenderDrawColor(renderer, 0, 0, 0, 255);
  if (frame && game.w && filter != retrodex::Filter::None) {
    drawParts();
  } else if (frame && game.w) {
    // Square pixels of the same size at any window size: first enlarged a
    // whole number of times, then brought to the right size softly.
    int k = std::max(1, (game.w + frameW - 1) / frameW);
    if (game.w == frameW * k || k * std::max(frameW, frameH) > 4096) {
      SDL_RenderClear(renderer);
      SDL_RenderCopy(renderer, frame, nullptr, &game);
    } else {
      if (!sharp || sharpW != frameW * k || sharpH != frameH * k) {
        if (sharp) SDL_DestroyTexture(sharp);
        sharpW = frameW * k;
        sharpH = frameH * k;
        sharp = SDL_CreateTexture(renderer, SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_TARGET, sharpW, sharpH);
        SDL_SetTextureScaleMode(sharp, SDL_ScaleModeLinear);
      }
      SDL_SetRenderTarget(renderer, sharp);
      SDL_RenderCopy(renderer, frame, nullptr, nullptr);
      SDL_SetRenderTarget(renderer, nullptr);
      SDL_RenderClear(renderer);
      SDL_RenderCopy(renderer, sharp, nullptr, &game);
    }
  } else {
    SDL_RenderClear(renderer);
  }
  if (page != Page::None) drawMenu();
  else drawPanel();
  if (!toast.empty() && page == Page::None) {
    if (SDL_TICKS_PASSED(SDL_GetTicks(), toastUntil)) {
      toast.clear();
      if (!toastNext.empty()) say(string(toastNext), 5000);
    } else {
      int size = ui.unit(h, w);
      int tw = ui.width(toast, size) + size * 2;
      SDL_Rect r = {(w - tw) / 2, h - size * 4, tw, size * 5 / 2};
      ui.panel(r, 0x261B57, 0x7CFFC4);
      ui.text(toast, w / 2, r.y + r.h / 2, size, 0xFFFFFF, Ui::Center);
    }
  }
}

// ---------------------------------------------------------------- menu

string Window::when(time_t time) const {
  struct tm at = *localtime(&time);
  time_t now = ::time(nullptr);
  struct tm today = *localtime(&now);
  char text[64];
  if (at.tm_yday == today.tm_yday && at.tm_year == today.tm_year) {
    snprintf(text, sizeof text, "%s %02d:%02d", t("today"), at.tm_hour, at.tm_min);
  } else {
    snprintf(text, sizeof text, "%02d/%02d/%d %02d:%02d", at.tm_mday, at.tm_mon + 1, at.tm_year + 1900, at.tm_hour, at.tm_min);
  }
  return text;
}

void Window::readSlots() {
  for (int s = 1; s <= SLOTS + QUICKS; s++) {
    Slot &slot = slots[s];
    if (slot.picture) SDL_DestroyTexture(slot.picture);
    slot = Slot();
    slot.time = fileTime(stateFile(s));
    std::vector<uint8_t> png;
    if (slot.time && readFile(pictureFile(s), png)) slot.picture = ui.picture(png, slot.w, slot.h);
  }
}

void Window::show(Page p) {
  page = p;
  if (p != Page::Keys) keysOnly = false;
  items.clear();
  chosen = firstShown = 0;
  // Nothing stays pressed in the game while the menu is open.
  gKeys = 0;
  gPad = 0;
  gPointerDown = false;
  gPaused = p != Page::None;
  auto cancel = [this] { show(Page::Main); };
  switch (p) {
    case Page::None:
      break;
    case Page::Main:
      items.push_back({t("continue"), [this] { show(Page::None); }});
      items.push_back({t("save"), [this] { show(Page::Save); }});
      items.push_back({t("load"), [this] { show(Page::Load); }});
      if (canUndoLoad && fileTime(beforeLoadFile()))
        items.push_back({t("undoLoad"), [this] { loadFrom(beforeLoadFile(), t("loadUndone"), true); }});
      // The menu stays: the next press is the next speed.
      items.push_back({t("speed", gSpeed), [this] {
        changeSpeed();
        items[chosen].text = t("speed", gSpeed);
      }});
      cheats = readCheats();
      items.push_back({cheatsTitle(), [this] { show(Page::Cheats); }});
      items.push_back({filterTitle(), [this] { show(Page::Filter); }});
      if (ds() && layout != "top-bottom")
        items.push_back({t("swap"), [this] {
          swapped = !swapped;
          show(Page::None);
        }});
      items.push_back({t("full"), [this] {
        fullscreen();
        show(Page::None);
      }});
      items.push_back({t("keys"), [this] { show(Page::Keys); }});
      items.push_back({t("restart"), [this] { show(Page::Restart); }});
      items.push_back({t("report"), [this] {
        report();
        show(Page::None);
        say(t("reported"), 4000);
      }});
      items.push_back({t("library"), [this] { quit = true; }});
      break;
    case Page::Keys:
      items.push_back({t(keysOnly ? "play" : "back"), [this] { menuBack(); }});
      break;
    case Page::Save:
    case Page::Load:
      readSlots();
      // To load: first the quick states of F5, when there are, in a row of their own.
      for (int n = p == Page::Load ? 0 : QUICKS; n < QUICKS + SLOTS; n++) {
        const int s = n < QUICKS ? QUICK + n : n - QUICKS + 1;
        if (s >= QUICK && !slots[s].time) continue;
        if (s == 1 && !items.empty()) items.back().lastOfRow = true;
        Item i;
        i.slot = s;
        i.lastOfRow = s == SLOTS;
        i.on = p == Page::Save || slots[s].time;
        i.action = [this, s, p] {
          if (p == Page::Load) loadState(s);
          else if (slots[s].time) {
            replacing = s;
            show(Page::Replace);
          } else saveState(s);
        };
        items.push_back(i);
      }
      items.push_back({t("cancel"), cancel});
      while (!items[chosen].on) chosen++;
      break;
    case Page::Filter:
      for (retrodex::Filter f : {retrodex::Filter::None, retrodex::Filter::Smooth, retrodex::Filter::LCD, retrodex::Filter::CRT}) {
        Item it;
        it.text = t((string("filter-") + retrodex::filterName(f)).c_str());
        it.value = f == filter ? t("cheatOn") : " ";
        it.action = [this, f] { pickFilter(f); };
        if (f == filter) chosen = (int)items.size();
        items.push_back(it);
      }
      items.push_back({t("back"), cancel});
      break;
    case Page::Restart:
      items.push_back({t("restart"), [this] {
        unlink(resumeFile().c_str());
        onCore([] {
          saveCartridge();
          core.reset();
        });
        show(Page::None);
      }});
      items.push_back({t("cancel"), cancel});
      chosen = 1;
      break;
    case Page::Cheats:
      for (size_t i = 0; i < cheats.list.size(); i++) {
        Item it;
        it.text = cheats.list[i].name;
        it.value = t(cheats.list[i].on ? "cheatOn" : "cheatOff");
        it.action = [this, i] {
          if (cheats.accepted || cheats.list[i].on) return turnCheat((int)i);
          cheatWanted = (int)i;
          show(Page::CheatsWarn);
        };
        items.push_back(it);
      }
      items.push_back({t("back"), cancel});
      break;
    case Page::CheatsWarn:
      items.push_back({t("cheatsWarnGo"), [this] {
        const int index = cheatWanted;
        bool ok = false;
        onCore([&] {
          if (!cartridgeWriting()) saveCartridge();
          ok = keepCopy();
        });
        if (ok) cheats.accepted = true;
        show(Page::Cheats);
        chosen = index;
        if (ok) turnCheat(index);
        else {
          show(Page::None);
          say(t("cheatError"), 5000);
        }
      }});
      items.push_back({t("cancel"), [this] {
        show(Page::Cheats);
        chosen = cheatWanted;
      }});
      break;
    case Page::Replace:
      items.push_back({t("replace"), [this] { saveState(replacing); }});
      items.push_back({t("cancel"), [this] { show(Page::Save); }});
      break;
  }
}

/** The page stays: on or off, in the file first and then in the game. */
void Window::turnCheat(int index) {
  retrodex::Cheat &cheat = cheats.list[index];
  cheat.on = !cheat.on;
  if (!writeCheats(cheats)) {
    cheat.on = !cheat.on;
    show(Page::None);
    return say(t("cheatError"), 5000);
  }
  onCore([this] { applyCheats(cheats); });
  items[index].value = t(cheat.on ? "cheatOn" : "cheatOff");
}

// "Report a problem": one line for the app, which saves it as a report of
// the player with the log of this game when the window closes
// (desktop/src/engine.ts). What helps for a GBA/DS game, never the ROM or saves.
static string jsonText(const string &in) {
  string out = "\"";
  for (unsigned char c : in) {
    if (c == '"' || c == '\\') out += '\\', out += (char)c;
    else if (c < 0x20) {
      char b[8];
      snprintf(b, sizeof b, "\\u%04x", c);
      out += b;
    } else out += (char)c;
  }
  return out + "\"";
}

void Window::report() {
  SDL_RendererInfo info = {};
  SDL_GetRendererInfo(renderer, &info);
  int ww = 0, wh = 0;
  SDL_GetWindowSize(window, &ww, &wh);
  const bool full = (SDL_GetWindowFlags(window) & SDL_WINDOW_FULLSCREEN_DESKTOP) == SDL_WINDOW_FULLSCREEN_DESKTOP;
  string line = "[Retrodex] report {\"console\":" + jsonText(gSystem) + ",\"title\":" + jsonText(gTitle) +
                ",\"rom_name\":" + jsonText(gRomName) + ",\"rom_size\":" + std::to_string(gRomSize) +
                ",\"layout\":" + jsonText(ds() ? layout : "single") + ",\"screens_swapped\":" + (swapped ? "true" : "false") +
                ",\"fullscreen\":" + (full ? "true" : "false") + ",\"window\":" + jsonText(std::to_string(ww) + "x" + std::to_string(wh)) +
                ",\"renderer\":" + jsonText(info.name ? info.name : "") + ",\"video_driver\":" + jsonText(SDL_GetCurrentVideoDriver() ? SDL_GetCurrentVideoDriver() : "") +
                ",\"fps\":" + std::to_string((double)gFps) + ",\"speed\":" + std::to_string((int)gSpeed) + ",\"cheats_on\":" + std::to_string(cheats.on()) + ",\"filter\":" + jsonText(retrodex::filterName(filter)) + "}";
  puts(line.c_str());
  fflush(stdout);
}

void Window::menuMove(int by) {
  int n = (int)items.size();
  for (int i = 0; i < n; i++) {
    chosen = (chosen + by + n) % n;
    if (items[chosen].on) return;
  }
}

void Window::menuPick() {
  if (chosen < (int)items.size() && items[chosen].on) {
    auto action = items[chosen].action; // the list changes while it runs
    action();
  }
}

/** Over the game, and from there back to it. */
void Window::showKeys() {
  keysOnly = true;
  show(Page::Keys);
}

void Window::menuBack() {
  if (keysOnly) {
    remind(3000);
    return show(Page::None);
  }
  show(page == Page::Main ? Page::None : page == Page::Replace ? Page::Save : page == Page::CheatsWarn ? Page::Cheats : Page::Main);
}

#ifdef __APPLE__
static const char *const KEYS_KEY = "Fn + F1"; // F1 alone changes the brightness
static const char *const FULL_KEY = "altEnter"; // F11 belongs to the system
#else
static const char *const KEYS_KEY = "F1";
static const char *const FULL_KEY = "F11";
#endif

/** The keyboard's keys, or with a controller only what is not written on it. */
std::vector<Window::Key> Window::keyRows() {
  auto bit = [](int button) { return 1u << button; };
  std::vector<Key> keys;
  keys.push_back({t("move"), t(pad ? "stick" : "arrows"),
                  bit(RETRO_DEVICE_ID_JOYPAD_UP) | bit(RETRO_DEVICE_ID_JOYPAD_DOWN) | bit(RETRO_DEVICE_ID_JOYPAD_LEFT) | bit(RETRO_DEVICE_ID_JOYPAD_RIGHT)});
  auto button = [&](const char *name, const string &key, int id) { keys.push_back({name, key, bit(id), name}); };
  if (!pad) {
    button("A", t("a"), RETRO_DEVICE_ID_JOYPAD_A);
    button("B", "X", RETRO_DEVICE_ID_JOYPAD_B);
    if (ds()) {
      button("X", "S", RETRO_DEVICE_ID_JOYPAD_X);
      button("Y", ui.keyName(SDL_SCANCODE_Z), RETRO_DEVICE_ID_JOYPAD_Y);
    }
  }
  if (ds() || gSystem == "gba") {
    button("L", pad ? "L1, L2" : ui.keyName(SDL_SCANCODE_Q), RETRO_DEVICE_ID_JOYPAD_L);
    button("R", pad ? "R1, R2" : ui.keyName(SDL_SCANCODE_W), RETRO_DEVICE_ID_JOYPAD_R);
  }
  if (!pad) button("START", t("space"), RETRO_DEVICE_ID_JOYPAD_START);
  button("SELECT", pad ? "Back / Share" : "Backspace", RETRO_DEVICE_ID_JOYPAD_SELECT);
  if (ds()) {
    keys.push_back({t("touch"), t("mouse")});
    keys.push_back({t("swapKey"), pad ? t("stickL") : "Tab"});
  }
  if (!pad) keys.push_back({t("speedKey"), ui.keyName(SDL_SCANCODE_F)});
  return keys;
}

/** F1: the full panel, the small one, none. A controller's buttons have the console's names: no small one. */
void Window::nextPanel() {
  panel = panel == Panel::None ? Panel::Full : panel == Panel::Full && !pad ? Panel::Small : Panel::None;
  if (panel == Panel::None) remind(3000);
}

/** In the top right corner, over the game: glass, and the row of a key lights up while it is held. */
void Window::drawPanel() {
  const int u = ui.unit(h, w);
  panelBox = {0, 0, 0, 0};
  if (panel == Panel::Small && pad) panel = Panel::Full;
  const string name = t("keys");
  if (panel == Panel::None) {
    if (SDL_TICKS_PASSED(SDL_GetTicks(), remindUntil)) return;
    const int cap = ui.width(KEYS_KEY, u) + u, wide = cap + ui.width(name, u) + u * 2;
    panelBox = {w - wide - u, u, wide, u * 2};
    ui.glass(panelBox, 0x1B1340, 215, 0x7CFFC4);
    ui.cap({panelBox.x + u / 2, panelBox.y + u * 3 / 8, cap, u * 5 / 4}, 0xF8F8F8, 0x8F83C9);
    ui.text(KEYS_KEY, panelBox.x + u / 2 + cap / 2, panelBox.y + u, u * 4 / 5, 0x160B3A, Ui::Center);
    ui.text(name, panelBox.x + cap + u, panelBox.y + u, u, 0xFFFFFF, Ui::Left);
    return;
  }
  const bool full = panel == Panel::Full;
  std::vector<Key> rows = keyRows();
  if (full) rows.push_back({"Menu", pad ? t("stickR") : "Esc"});
  else rows.erase(std::remove_if(rows.begin(), rows.end(), [](const Key &k) { return !k.bits; }), rows.end());
  const int line = std::min(u * 9 / 5, (h - u * 5) / (int)rows.size());
  const int size = std::min(u * 9 / 10, line * 3 / 5);
  const int cap = u * (pad ? 9 : 6), mark = u * 3;
  const int wide = full ? cap + mark + u * 11 : cap + mark + u * 3 / 2;
  panelBox = {w - wide - u, u, wide, line * (int)rows.size() + u * 5 / 2};
  ui.glass(panelBox, 0x1B1340, 166, 0x7A62F0);
  const string next = string(KEYS_KEY) + ": " + t(full && !pad ? "smaller" : "close");
  int y = panelBox.y + u / 4;
  if (full) {
    ui.text(name, panelBox.x + u / 2, y + u, u * 6 / 5, 0x7CFFC4, Ui::Left);
    ui.text(next, panelBox.x + wide - u / 2, y + u, size, 0xFFFFFF, Ui::Right);
    y += u * 2;
  } else ui.text(next, panelBox.x + wide / 2, panelBox.y + panelBox.h - u, size, 0xFFFFFF, Ui::Center);
  const uint32_t held = gKeys | gPad;
  const int x = panelBox.x + u / 2;
  for (const Key &k : rows) {
    if (held & k.bits) ui.tint({panelBox.x + 3, y, wide - 6, line}, 0x7CFFC4, 120);
    ui.cap({x, y + line / 10, cap, line * 4 / 5}, 0xF8F8F8, 0x8F83C9);
    ui.text(k.key, x + cap / 2, y + line / 2 - line / 20, size, 0x160B3A, Ui::Center, cap - u / 2);
    const int middle = x + cap + mark / 2;
    if (!k.badge.empty()) {
      const uint32_t color = k.badge == "A" ? 0x7CFFC4 : k.badge == "B" ? 0xFF7AA8 : k.badge == "X" ? 0x7A62F0 : k.badge == "Y" ? 0xFFD166 : 0x5646A0;
      const int d = line * 4 / 5, badge = k.badge.size() > 1 ? mark - u / 4 : d;
      ui.cap({middle - badge / 2, y + line / 10, badge, d}, color, color);
      ui.text(k.badge, middle, y + line / 2, k.badge.size() > 1 ? size * 2 / 3 : size, k.badge == "A" || k.badge == "B" || k.badge == "Y" ? 0x160B3A : 0xFFFFFF, Ui::Center, badge - 4);
    }
    if (full) ui.text(k.badge.empty() ? k.what : string(t("button")) + " " + k.badge, x + cap + mark + u / 4, y + line / 2, size, 0xFFFFFF, Ui::Left, wide - cap - mark - u * 5 / 4);
    else if (k.badge.empty()) ui.text("+", middle, y + line / 2, size, 0xFFFFFF, Ui::Center);
    y += line;
  }
}

void Window::drawMenu() {
  // The page of the filters lets the game be seen: it is there to choose how it looks.
  SDL_SetRenderDrawColor(renderer, 7, 5, 26, page == Page::Filter ? 0 : 190);
  SDL_RenderFillRect(renderer, nullptr);
  const int u = ui.unit(h, w);
  const bool cards = page == Page::Save || page == Page::Load;
  const string title = page == Page::Save      ? t("saveTitle")
                       : page == Page::Load    ? t("loadTitle")
                       : page == Page::Replace ? t("replaceTitle", replacing)
                       : page == Page::Keys    ? string(t("keys"))
                       : page == Page::Restart ? string(t("restartTitle"))
                       : page == Page::Cheats  ? cheatsTitle()
                       : page == Page::Filter  ? string(t("filter"))
                       : page == Page::CheatsWarn ? string(t("cheatsWarnTitle"))
                                               : gTitle;
  // Closer together when the window is low: the main menu is long.
  const int line = page == Page::Main ? std::min(u * 5 / 2, (h - u * 6) / (int)items.size() - u / 3) : u * 5 / 2;
  int bw = std::min(w - u * 2, u * (cards || page == Page::CheatsWarn ? 38 : page == Page::Cheats ? 32 : 26));

  // The page has L and R in one row and ours at the end: it is all there is to read.
  std::vector<std::pair<string, string>> keys;
  if (page == Page::Keys) {
    for (const Key &k : keyRows()) {
      if (k.badge == "R") keys.back() = {"L / R", keys.back().second + " / " + k.key};
      else keys.push_back({k.what, k.key});
    }
    keys.push_back({t("quickSave"), "F5"});
    keys.push_back({t("quickLoad"), "F8"});
    keys.push_back({t("full"), t(FULL_KEY)});
    keys.push_back({t("keys"), KEYS_KEY});
    keys.push_back({"Menu", pad ? t("stickR") : "Esc"});
  }

  const int gap = u * 2 / 3;
  const int cardW = (bw - u * 2 - gap * (SLOTS - 1)) / SLOTS;
  const int cardH = cardW * 2 / 3 + u * 4;
  std::vector<string> notes;
  if (page == Page::Restart) notes = {t("restartBody"), t("restartBody2")};
  if (page == Page::Cheats) notes = cheats.list.empty() ? std::vector<string>{t("cheatsNone1"), t("cheatsNone2")} : std::vector<string>{t("cheatsNote")};
  if (page == Page::CheatsWarn) notes = {t("cheatsWarn1"), t("cheatsWarn2"), t("cheatsWarn3")};
  if (page == Page::Filter) {
    // Of the one under the cursor; on "Back", of the one in use.
    static const char *const NAMES[] = {"none", "smooth", "lcd", "crt"};
    notes = {t((string("note-") + (chosen < 4 ? NAMES[chosen] : retrodex::filterName(filter))).c_str())};
  }
  const int noteH = notes.empty() ? 0 : u + (int)notes.size() * u * 3 / 2;
  // Closer together when the window is low: the DS has many.
  const int row = keys.empty() ? 0 : std::min(u * 2, (h - u * 9) / (int)keys.size());
  int bh = u * 4 + (int)keys.size() * row + (keys.empty() ? 0 : u) + noteH + u;
  int cardRows = 0;
  for (const Item &it : items) cardRows += it.lastOfRow;
  // The cheats can be more than fit: the list follows the chosen one.
  int shown = (int)items.size();
  if (page == Page::Cheats) shown = std::max(1, std::min(shown, (h - bh) / (line + gap / 2)));
  firstShown = std::max(chosen - shown + 1, std::min(firstShown, std::min(chosen, (int)items.size() - shown)));
  bh += cards ? cardRows * (cardH + gap) + line : shown * (line + gap / 2);
  SDL_Rect box = {(w - bw) / 2, std::max(0, page == Page::Filter ? h - bh - u : (h - bh) / 2), bw, bh};
  ui.panel(box, 0x1B1340, 0x5B3FD9);
  ui.text(title, w / 2, box.y + u * 2, u * 5 / 4, 0xFFFFFF, Ui::Center, bw - u * 2);
  int y = box.y + u * 4;
  for (auto &k : keys) {
    ui.text(k.first, box.x + u * 2, y + row / 2, u, 0xB9B0E0, Ui::Left);
    ui.text(k.second, box.x + bw - u * 2, y + row / 2, u, 0xFFFFFF, Ui::Right);
    y += row;
  }
  if (!keys.empty()) y += u;
  for (size_t i = 0; i < notes.size(); i++) ui.text(notes[i], w / 2, y + u / 2 + (int)i * u * 3 / 2, u, 0xB9B0E0, Ui::Center, bw - u * 2);
  y += noteH;
  if (shown < (int)items.size()) {
    const int all = shown * (line + gap / 2) - gap / 2, n = (int)items.size();
    ui.fill({box.x + bw - u * 3 / 4, y + all * firstShown / n, u / 4, all * shown / n}, 0x7A62F0);
  }
  int x = box.x + u;
  for (size_t i = 0; i < items.size(); i++) {
    Item &it = items[i];
    const bool now = (int)i == chosen;
    if ((int)i < firstShown || (int)i >= firstShown + shown) {
      it.box = {0, 0, 0, 0};
      continue;
    }
    if (it.slot) {
      const Slot &s = slots[it.slot];
      it.box = {x, y, cardW, cardH};
      ui.panel(it.box, now ? 0x33266E : 0x261B57, now ? 0x7CFFC4 : 0x33266E);
      SDL_Rect view = {x + u / 2, y + u / 2, cardW - u, (cardW - u) * 2 / 3};
      ui.fill(view, 0x0F0A24);
      if (s.picture) {
        double k = std::min((double)view.w / s.w, (double)view.h / s.h);
        SDL_Rect at = {0, 0, (int)(s.w * k), (int)(s.h * k)};
        at.x = view.x + (view.w - at.w) / 2;
        at.y = view.y + (view.h - at.h) / 2;
        SDL_RenderCopy(renderer, s.picture, nullptr, &at);
      }
      ui.text(slotName(it.slot), x + u / 2, view.y + view.h + u, u, it.on ? 0xFFFFFF : 0x6E63A0, Ui::Left, cardW - u);
      ui.text(s.time ? when(s.time) : string(t("empty")), x + u / 2, view.y + view.h + u * 5 / 2, u * 4 / 5, 0xB9B0E0, Ui::Left, cardW - u);
      x += cardW + gap;
      if (it.lastOfRow) {
        x = box.x + u;
        y += cardH + gap;
      }
    } else {
      it.box = {box.x + u, y, bw - u * 2, line};
      ui.panel(it.box, now ? 0x5B3FD9 : 0x261B57, now ? 0x7CFFC4 : 0x261B57);
      if (it.value.empty()) ui.text(it.text, w / 2, y + line / 2, u, 0xFFFFFF, Ui::Center, bw - u * 3);
      else {
        const bool on = it.value == t("cheatOn");
        const int wide = ui.width(it.value, u);
        ui.text(it.text, it.box.x + u, y + line / 2, u, 0xFFFFFF, Ui::Left, it.box.w - wide - u * 3);
        ui.text(it.value, it.box.x + it.box.w - u, y + line / 2, u, on ? 0x7CFFC4 : 0xB9B0E0, Ui::Right);
      }
      y += line + gap / 2;
    }
  }
}

// ---------------------------------------------------------------- save states

void Window::saveState(int slot) {
  std::vector<uint8_t> data;
  onCore([&] {
    data.resize(core.serialize_size());
    if (data.empty() || !core.serialize(data.data(), data.size())) data.clear();
    saveCartridge();
  });
  // The last quick states stay behind the new one: a press at the wrong moment does not lose the good one.
  if (!data.empty() && slot == QUICK) {
    for (int older = QUICK + QUICKS - 1; older > QUICK; older--) {
      if (!moveFile(stateFile(older - 1), stateFile(older))) continue;
      if (!moveFile(pictureFile(older - 1), pictureFile(older))) unlink(pictureFile(older).c_str());
    }
  }
  bool ok = !data.empty() && writeFile(stateFile(slot), data.data(), data.size());
  if (ok) {
    std::vector<uint32_t> pixels;
    int pw, ph;
    {
      std::lock_guard<std::mutex> lock(gVideoLock);
      pixels = gFrame;
      pw = gFrameW;
      ph = gFrameH;
    }
    std::vector<uint8_t> png = Ui::png(pixels, pw, ph, THUMB);
    if (png.empty() || !writeFile(pictureFile(slot), png.data(), png.size())) unlink(pictureFile(slot).c_str());
  }
  show(Page::None);
  say(!ok ? string(t("error")) : slot == QUICK ? string(t("quickSaved")) : t("saved", slot));
}

void Window::loadState(int slot) {
  if (!fileTime(stateFile(slot))) return say(t(slot == QUICK ? "quickNone" : "none"));
  loadFrom(stateFile(slot), slot >= QUICK ? string(t("quickLoaded")) : t("loaded", slot));
}

/** [undo]: back to the moment before the last state was loaded. */
void Window::loadFrom(const string &file, const string &done, bool undo) {
  std::vector<uint8_t> data, now;
  bool ok = readFile(file, data) && !data.empty();
  if (ok) onCore([&] {
    // The save of the game as it was: a copy, in case the state was picked by mistake.
    if (!cartridgeWriting()) saveCartridge();
    keepCopy();
    // And the moment of now, for "Undo the last load".
    if (!undo) {
      now.resize(core.serialize_size());
      if (now.empty() || !core.serialize(now.data(), now.size())) now.clear();
    }
    ok = core.unserialize(data.data(), data.size());
  });
  // Without room the state is loaded all the same, without the way back.
  if (ok) canUndoLoad = !undo && !now.empty() && writeFile(beforeLoadFile(), now.data(), now.size());
  show(Page::None);
  say(ok ? done : string(t("error")));
}

// ---------------------------------------------------------------- input

/** By position on the keyboard: S above X, Z and C at its sides, as X, Y, A and B on the console. */
static int buttonOf(SDL_Scancode key) {
  switch (key) {
    case SDL_SCANCODE_UP: return RETRO_DEVICE_ID_JOYPAD_UP;
    case SDL_SCANCODE_DOWN: return RETRO_DEVICE_ID_JOYPAD_DOWN;
    case SDL_SCANCODE_LEFT: return RETRO_DEVICE_ID_JOYPAD_LEFT;
    case SDL_SCANCODE_RIGHT: return RETRO_DEVICE_ID_JOYPAD_RIGHT;
    case SDL_SCANCODE_C:
    case SDL_SCANCODE_RETURN:
    case SDL_SCANCODE_KP_ENTER: return RETRO_DEVICE_ID_JOYPAD_A;
    case SDL_SCANCODE_X: return RETRO_DEVICE_ID_JOYPAD_B;
    case SDL_SCANCODE_S: return RETRO_DEVICE_ID_JOYPAD_X;
    case SDL_SCANCODE_Z: return RETRO_DEVICE_ID_JOYPAD_Y;
    case SDL_SCANCODE_Q: return RETRO_DEVICE_ID_JOYPAD_L;
    case SDL_SCANCODE_W: return RETRO_DEVICE_ID_JOYPAD_R;
    case SDL_SCANCODE_SPACE: return RETRO_DEVICE_ID_JOYPAD_START;
    case SDL_SCANCODE_BACKSPACE: return RETRO_DEVICE_ID_JOYPAD_SELECT;
    default: return -1;
  }
}

void Window::press(SDL_Keysym key, bool down) {
  if (down) {
    const bool alt = key.mod & (KMOD_ALT | KMOD_GUI);
    if (key.scancode == SDL_SCANCODE_F11 || (alt && (key.scancode == SDL_SCANCODE_RETURN || key.scancode == SDL_SCANCODE_KP_ENTER))) return fullscreen();
    if (key.scancode == SDL_SCANCODE_F1) return page == Page::Keys ? menuBack() : page == Page::None ? nextPanel() : showKeys();
    if (page != Page::None) {
      switch (key.scancode) {
        case SDL_SCANCODE_UP:
        case SDL_SCANCODE_LEFT: return menuMove(-1);
        case SDL_SCANCODE_DOWN:
        case SDL_SCANCODE_RIGHT: return menuMove(1);
        case SDL_SCANCODE_RETURN:
        case SDL_SCANCODE_KP_ENTER:
        case SDL_SCANCODE_SPACE:
        case SDL_SCANCODE_C: return menuPick();
        case SDL_SCANCODE_ESCAPE:
        case SDL_SCANCODE_X: return menuBack();
        default: return;
      }
    }
    if (key.scancode == SDL_SCANCODE_ESCAPE) return show(Page::Main);
    if (key.scancode == SDL_SCANCODE_TAB && ds() && !alt) {
      swapped = !swapped;
      return;
    }
    if (alt) return;
    if (key.scancode == SDL_SCANCODE_F) return changeSpeed();
    // Apart from each other and from the keys of the game: neither is pressed by mistake for the other.
    if (key.scancode == SDL_SCANCODE_F10 && gSubsOn) return tell("key");
    if (key.scancode == SDL_SCANCODE_F5) return saveState(QUICK);
    if (key.scancode == SDL_SCANCODE_F8) return loadState(QUICK);
  }
  int b = buttonOf(key.scancode);
  if (b < 0) return;
  if (down && page == Page::None) gKeys |= 1u << b;
  else gKeys &= ~(1u << b);
}

/** One controller plays: the first there is, until it goes away. */
void Window::openPad() {
  for (int i = 0; i < SDL_NumJoysticks() && !pad; i++)
    if (SDL_IsGameController(i)) pad = SDL_GameControllerOpen(i);
}

void Window::padButton(int button, bool down) {
  if (down && (button == SDL_CONTROLLER_BUTTON_GUIDE || button == SDL_CONTROLLER_BUTTON_RIGHTSTICK))
    return page == Page::None ? show(Page::Main) : show(Page::None);
  if (down && button == SDL_CONTROLLER_BUTTON_LEFTSTICK && ds() && page == Page::None) {
    swapped = !swapped;
    return;
  }
  if (page != Page::None) {
    if (!down) return;
    switch (button) {
      case SDL_CONTROLLER_BUTTON_DPAD_UP:
      case SDL_CONTROLLER_BUTTON_DPAD_LEFT: return menuMove(-1);
      case SDL_CONTROLLER_BUTTON_DPAD_DOWN:
      case SDL_CONTROLLER_BUTTON_DPAD_RIGHT: return menuMove(1);
      case SDL_CONTROLLER_BUTTON_A:
      case SDL_CONTROLLER_BUTTON_START: return menuPick();
      case SDL_CONTROLLER_BUTTON_B: return menuBack();
      default: return;
    }
  }
  static const std::map<int, int> buttons = {
      {SDL_CONTROLLER_BUTTON_A, RETRO_DEVICE_ID_JOYPAD_A},
      {SDL_CONTROLLER_BUTTON_B, RETRO_DEVICE_ID_JOYPAD_B},
      {SDL_CONTROLLER_BUTTON_X, RETRO_DEVICE_ID_JOYPAD_X},
      {SDL_CONTROLLER_BUTTON_Y, RETRO_DEVICE_ID_JOYPAD_Y},
      {SDL_CONTROLLER_BUTTON_BACK, RETRO_DEVICE_ID_JOYPAD_SELECT},
      {SDL_CONTROLLER_BUTTON_START, RETRO_DEVICE_ID_JOYPAD_START},
      {SDL_CONTROLLER_BUTTON_LEFTSHOULDER, RETRO_DEVICE_ID_JOYPAD_L},
      {SDL_CONTROLLER_BUTTON_RIGHTSHOULDER, RETRO_DEVICE_ID_JOYPAD_R},
      {SDL_CONTROLLER_BUTTON_DPAD_UP, RETRO_DEVICE_ID_JOYPAD_UP},
      {SDL_CONTROLLER_BUTTON_DPAD_DOWN, RETRO_DEVICE_ID_JOYPAD_DOWN},
      {SDL_CONTROLLER_BUTTON_DPAD_LEFT, RETRO_DEVICE_ID_JOYPAD_LEFT},
      {SDL_CONTROLLER_BUTTON_DPAD_RIGHT, RETRO_DEVICE_ID_JOYPAD_RIGHT},
  };
  auto it = buttons.find(button);
  if (it == buttons.end()) return;
  if (down) gPad |= 1u << it->second;
  else gPad &= ~(1u << it->second);
}

/** The core finds the touch screen in its picture by itself. */
void Window::pointer(int x, int y, bool down) {
  int ww, wh;
  SDL_GetWindowSize(window, &ww, &wh);
  if (!ww || !wh) return;
  x = x * w / ww;
  y = y * h / wh;
  if (page != Page::None) {
    for (size_t i = 0; i < items.size(); i++) {
      SDL_Point p = {x, y};
      if (!items[i].on || !SDL_PointInRect(&p, &items[i].box)) continue;
      chosen = (int)i;
      if (down) return menuPick();
    }
    return;
  }
  if (!ds()) {
    // On a DS the mouse is the touch screen: there only F1.
    SDL_Point p = {x, y};
    if (down && SDL_PointInRect(&p, &panelBox)) nextPanel();
    return;
  }
  if (!game.w || !game.h) return;
  auto scaled = [](int at, int size) { return std::max(-32767, std::min(32767, (int)((2.0 * at / size - 1) * 32767))); };
  gPointerX = scaled(x - game.x, game.w);
  gPointerY = scaled(y - game.y, game.h);
  gPointerDown = down;
}

void Window::events() {
  SDL_Event e;
  while (SDL_PollEvent(&e)) {
    switch (e.type) {
      case SDL_QUIT:
        quit = true;
        break;
      case SDL_KEYDOWN:
        if (!e.key.repeat || (page != Page::None && !(e.key.keysym.mod & (KMOD_ALT | KMOD_GUI)) && e.key.keysym.scancode != SDL_SCANCODE_F11)) press(e.key.keysym, true);
        break;
      case SDL_KEYUP:
        press(e.key.keysym, false);
        break;
      case SDL_MOUSEBUTTONDOWN:
        if (e.button.button == SDL_BUTTON_LEFT) pointer(e.button.x, e.button.y, true);
        break;
      case SDL_MOUSEWHEEL:
        if (page == Page::Cheats && e.wheel.y) menuMove(e.wheel.y > 0 ? -1 : 1);
        break;
      case SDL_MOUSEBUTTONUP:
        if (e.button.button == SDL_BUTTON_LEFT && page == Page::None) gPointerDown = false;
        break;
      case SDL_MOUSEMOTION:
        if (page != Page::None) pointer(e.motion.x, e.motion.y, false);
        else if (gPointerDown) pointer(e.motion.x, e.motion.y, true);
        else if (!ds()) remind(3000);
        break;
      case SDL_CONTROLLERDEVICEADDED:
        if (!pad) {
          openPad();
          if (pad) say(t("hintPad"), 5000);
        }
        break;
      case SDL_CONTROLLERDEVICEREMOVED:
        if (pad && e.cdevice.which == SDL_JoystickInstanceID(SDL_GameControllerGetJoystick(pad))) {
          SDL_GameControllerClose(pad);
          pad = nullptr;
          gPad = 0;
          stickX = stickY = 0;
          openPad();
        }
        break;
      case SDL_CONTROLLERBUTTONDOWN:
      case SDL_CONTROLLERBUTTONUP:
        padButton(e.cbutton.button, e.type == SDL_CONTROLLERBUTTONDOWN);
        break;
      case SDL_CONTROLLERAXISMOTION:
        // The left stick as arrows, the triggers as L and R.
        if (e.caxis.axis == SDL_CONTROLLER_AXIS_LEFTX || e.caxis.axis == SDL_CONTROLLER_AXIS_LEFTY) {
          const bool x = e.caxis.axis == SDL_CONTROLLER_AXIS_LEFTX;
          int &old = x ? stickX : stickY;
          // Let go a little nearer to the centre than where it starts, so it does not flicker.
          const int edge = old ? 10000 : 15000;
          const int now = e.caxis.value > edge ? 1 : e.caxis.value < -edge ? -1 : 0;
          if (now == old) break;
          const int less = x ? SDL_CONTROLLER_BUTTON_DPAD_LEFT : SDL_CONTROLLER_BUTTON_DPAD_UP;
          const int more = x ? SDL_CONTROLLER_BUTTON_DPAD_RIGHT : SDL_CONTROLLER_BUTTON_DPAD_DOWN;
          if (old) padButton(old < 0 ? less : more, false);
          if (now) padButton(now < 0 ? less : more, true);
          old = now;
        } else if (e.caxis.axis == SDL_CONTROLLER_AXIS_TRIGGERLEFT || e.caxis.axis == SDL_CONTROLLER_AXIS_TRIGGERRIGHT) {
          const uint32_t bit = 1u << (e.caxis.axis == SDL_CONTROLLER_AXIS_TRIGGERLEFT ? RETRO_DEVICE_ID_JOYPAD_L : RETRO_DEVICE_ID_JOYPAD_R);
          if (page == Page::None && e.caxis.value > 12000) gPad |= bit;
          else if (e.caxis.value < 8000 && !SDL_GameControllerGetButton(pad, e.caxis.axis == SDL_CONTROLLER_AXIS_TRIGGERLEFT ? SDL_CONTROLLER_BUTTON_LEFTSHOULDER : SDL_CONTROLLER_BUTTON_RIGHTSHOULDER))
            gPad &= ~bit;
        }
        break;
      case SDL_WINDOWEVENT:
        // A key released while another window was in front would stay pressed.
        if (e.window.event == SDL_WINDOWEVENT_FOCUS_LOST) {
          gKeys = 0;
          gPointerDown = false;
        }
        break;
    }
  }
}

// ---------------------------------------------------------------- automatic trials

bool Window::shot(const string &file) {
  std::vector<uint32_t> pixels((size_t)w * h);
  if (SDL_RenderReadPixels(renderer, nullptr, SDL_PIXELFORMAT_ARGB8888, pixels.data(), w * 4) != 0) return false;
  for (auto &p : pixels) p |= 0xff000000;
  std::vector<uint8_t> png = Ui::png(pixels, w, h, 4096);
  return writeFile(file, png.data(), png.size());
}

void Window::runScript() {
  if (waiting > 0) {
    waiting--;
    return;
  }
  if (step >= script.size()) return;
  const string line = script[step++];
  const size_t space = line.find(' ');
  const string word = line.substr(0, space), rest = space == string::npos ? "" : line.substr(space + 1);
  if (word == "wait") waiting = atoi(rest.c_str());
  else if (word == "down" || word == "up" || word == "key") {
    SDL_Keysym k = {};
    k.scancode = SDL_GetScancodeFromName(rest.c_str());
    if (word != "up") press(k, true);
    if (word == "key") waiting = 6;
    if (word == "key") script.insert(script.begin() + step, "up " + rest);
    if (word == "up") press(k, false);
  } else if (word == "pad") {
    // A controller that is not there: "pad on", "pad off", "pad down a", "pad up a".
    static SDL_Joystick *joystick = nullptr;
    if (rest == "on") {
      const int at = SDL_JoystickAttachVirtual(SDL_JOYSTICK_TYPE_GAMECONTROLLER, SDL_CONTROLLER_AXIS_MAX, SDL_CONTROLLER_BUTTON_MAX, 0);
      joystick = SDL_JoystickOpen(at);
      ::say("controller %s", joystick ? "ok" : SDL_GetError());
    } else if (rest == "off") {
      SDL_JoystickDetachVirtual(SDL_NumJoysticks() - 1);
      SDL_JoystickClose(joystick);
    } else {
      const bool down = rest.rfind("down ", 0) == 0;
      SDL_JoystickSetVirtualButton(joystick, SDL_GameControllerGetButtonFromString(rest.c_str() + rest.find(' ') + 1), down);
    }
  } else if (word == "click" || word == "touch") {
    double x = 0, y = 0;
    sscanf(rest.c_str(), "%lf %lf", &x, &y);
    int ww, wh;
    SDL_GetWindowSize(window, &ww, &wh);
    pointer((int)(x * ww), (int)(y * wh), true);
    if (word == "click") waiting = 6;
    if (word == "click") script.insert(script.begin() + step, "release");
  } else if (word == "release") gPointerDown = false;
  else if (word == "size") {
    int a = 0, b = 0;
    sscanf(rest.c_str(), "%d %d", &a, &b);
    SDL_SetWindowSize(window, a, b);
  } else if (word == "shot") ::say("shot %s %s", rest.c_str(), shot(rest) ? "ok" : "failed");
  else if (word == "quit") quit = true;
  else if (word == "die") _exit(0); // as when the system closes the program
}

void Window::loop() {
  const bool trial = !script.empty();
  bool told = false;
  while (!quit) {
    const Uint32 start = SDL_GetTicks();
    events();
    if (trial) runScript();
    place();
    tellPlace();
    draw();
    // Before showing it: afterwards the picture may be gone.
    if (trial && step < script.size() && script[step].rfind("shot ", 0) == 0 && !waiting) runScript();
    SDL_RenderPresent(renderer);
    if (!told && frame) {
      // The app waits for this line before it steps aside.
      told = true;
      puts("[Retrodex] window open");
      fflush(stdout);
      SDL_RaiseWindow(window);
    }
    // Where the monitor does not set the pace (hidden window, no vsync).
    const Uint32 spent = SDL_GetTicks() - start;
    if (spent < 4) SDL_Delay(6);
  }
}

void Window::finish(const std::atomic<bool> &done) {
  page = Page::None;
  panel = Panel::None;
  remindUntil = 0;
  say(t("finishing"), 60000);
  while (!done) {
    SDL_PumpEvents();
    SDL_FlushEvents(SDL_FIRSTEVENT, SDL_LASTEVENT);
    place();
    draw();
    SDL_RenderPresent(renderer);
    SDL_Delay(6);
  }
}

// ---------------------------------------------------------------- start

static int applyPatch(const char *rom, const char *patch, const char *out) {
  uint8_t head[8] = {0};
  FILE *f = fopen(patch, "rb");
  size_t n = f ? fread(head, 1, sizeof head, f) : 0;
  if (!f) {
    fputs("io:cannot read the patch\n", stderr);
    return 1;
  }
  fclose(f);
  char error[512] = "";
  unlink(out);
  const rdx_patch_format format = rdx_patch_detect(head, n);
  const int result = format == RDX_PATCH_NONE     ? -1
                     : format == RDX_PATCH_VCDIFF ? rdx_xdelta_apply(rom, patch, out, error, sizeof error)
                                                  : rdx_rompatch_apply(rom, patch, out, error, sizeof error);
  if (result == 0) return 0;
  unlink(out);
  fprintf(stderr, "%s\n", format == RDX_PATCH_NONE ? "patch:unknown kind of patch" : error);
  return 1;
}

int main(int argc, char **argv) {
#ifdef _WIN32
  _fmode = _O_BINARY;
#endif
  if (argc == 5 && !strcmp(argv[1], "--patch")) return applyPatch(argv[2], argv[3], argv[4]);
  string rom;
  bool firstTime = false;
  for (int i = 1; i + 1 < argc; i += 2) {
    const string k = argv[i], v = argv[i + 1];
    if (k == "--system") gSystem = v;
    else if (k == "--rom") rom = v;
    else if (k == "--saves") gSaves = v;
    else if (k == "--copies") gCopies = v;
    else if (k == "--data") gData = v;
    else if (k == "--title") gTitle = v;
    else if (k == "--lang") gLang = v;
    else if (k == "--keys") firstTime = v == "first";
    else if (k == "--subs") gSubs = v;
  }
  if (gSystem.empty() || rom.empty() || gSaves.empty() || gData.empty()) {
    fputs("usage: handheld --system gba|gb|gbc|nds --rom FILE --saves DIR --data DIR [--copies DIR] [--title TEXT] [--lang it] [--keys first] [--subs NAMES]\n", stderr);
    return 2;
  }
  gRomName = rom.substr(rom.find_last_of("/\\") + 1);
  gCheatsFile = rom.substr(0, rom.size() - gRomName.size()) + "cheats.txt";
  struct stat romInfo;
  if (stat(rom.c_str(), &romInfo) == 0) gRomSize = (long long)romInfo.st_size;
  string error;
  if (!startGame(rom, error)) {
    say("cannot start: %s", error.c_str());
    return 1;
  }
  // Some cores load a state only once they have run.
  for (int i = 0; i < 3; i++) core.run();
  // Of the run before: its way back is not offered any more.
  unlink((gSaves + "/before-load.state").c_str());
  const bool resumed = loadResume();
  applyCheats(readCheats());
  Window window;
  if (!window.open(resumed)) {
    say("cannot open the window: %s", SDL_GetError());
    return 1;
  }
  // Never played on this computer: which key is which button.
  if (firstTime) window.showKeys();
  SDL_AudioDeviceID sound = 0;
  if (SDL_InitSubSystem(SDL_INIT_AUDIO) == 0) {
    SDL_AudioSpec want = {}, got;
    want.freq = (int)(gRate + 0.5);
    want.format = AUDIO_S16SYS;
    want.channels = 2;
    want.samples = 512;
    want.callback = soundThread;
    sound = SDL_OpenAudioDevice(nullptr, 0, &want, &got, 0);
  }
  gSound = sound != 0;
  if (sound) SDL_PauseAudioDevice(sound, 0);
  else say("no sound: %s", SDL_GetError());

  keepRoom();
  gRunning = true;
  std::thread runner(coreThread), subtitles;
  if (!gSubs.empty() && (gSystem == "gba" || gSystem == "nds")) {
    gSubsOn = true;
    subtitles = std::thread(subtitlesThread, rom);
  }
  window.loop();
  gSubsOn = false;
  if (subtitles.joinable()) subtitles.join();
  // No sound and no buttons from here on.
  gPaused = true;
  gKeys = gPad = 0;
  gPointerDown = false;
  bool writing = false;
  onCore([&] { writing = cartridgeWriting(); });
  if (writing) {
    std::atomic<bool> done{false};
    std::thread wait([&] {
      onCore(finishCartridge);
      done = true;
    });
    window.finish(done);
    wait.join();
  }
  window.hide();
  do onCore(saveCartridge);
  while (gNotSaved && window.askAgain());
  onCore(saveResume);
  gRunning = false;
  runner.join();
  if (sound) SDL_CloseAudioDevice(sound);
  window.close();
  core.unload_game();
  core.deinit();
  if (gTranslator) remove(translatorFile().c_str());
  SDL_Quit();
  return 0;
}
