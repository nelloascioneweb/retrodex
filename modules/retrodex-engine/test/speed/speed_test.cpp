// The sound of a faster GBA / DS game (ios/RetrodexEmuSpeed.h), with a made-up
// clock: a device that keeps up, one that does not, and the way back to 1x.
//   c++ -std=c++17 -Wall speed_test.cpp -o speed_test && ./speed_test
#include "../../ios/RetrodexEmuSpeed.h"

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <vector>

static const size_t RING = 1 << 15;
static const double RATE = 32768, FPS = 60;
static const size_t BLOCK = 512;

struct Result { double speed, silent, waiting; };

struct Device {
  std::vector<int16_t> ring = std::vector<int16_t>(RING * 2);
  size_t written = 0, played = 0;
  double now = 0, next = 0, sound = 0;
  retrodex::SpeedSound reader;

  /** [slowest]: how long the device needs for one frame, in seconds. */
  Result run(int speed, double slowest, double seconds) {
    size_t frames = 0, silent = 0, total = 0;
    const double end = now + seconds, half = now + seconds / 2;
    while (now < end) {
      if (next <= sound) {
        now = next;
        for (int i = 0; i < RATE / FPS; i++, written++)
          if (written - played < RING) ring[(written & (RING - 1)) * 2] = ring[(written & (RING - 1)) * 2 + 1] = 1000;
        if (now > half) frames++;
        next += std::max(slowest, retrodex::frameSeconds(FPS, speed, true, written - played, RATE));
      } else {
        now = sound;
        const size_t used = reader.read(ring.data(), RING, played, written - played, RATE, speed, BLOCK, [&](size_t, int16_t l, int16_t r) {
          if (l != r) std::abort();
          if (now > half) total++, silent += l == 0;
        });
        if (used > written - played) std::abort();
        played += used;
        sound += BLOCK / RATE;
      }
    }
    return {frames / (seconds / 2) / FPS, (double)silent / total, retrodex::soundWaiting(written - played, RATE, speed)};
  }
};

static void check(const char *what, Result r, double speed) {
  std::printf("%s: %.2fx, silent %.2f%%, waiting %.0f ms\n", what, r.speed, r.silent * 100, r.waiting * 1000);
  if (std::fabs(r.speed - speed) > 0.06 * speed || r.silent > 0.001 || r.waiting > 0.2) {
    std::puts("FAILED");
    std::exit(1);
  }
}

int main() {
  for (int speed = 1; speed <= 3; speed++) check("keeps up", Device().run(speed, 0, 20), speed);
  check("asked 3x, can do 1.7x", Device().run(3, 1 / (FPS * 1.7), 20), 1.7);
  check("asked 2x, can do 1.2x", Device().run(2, 1 / (FPS * 1.2), 20), 1.2);
  Device d;
  d.run(3, 0, 10);
  check("3x and back to 1x", d.run(1, 0, 2), 1);
  if (retrodex::nextSpeed(1) != 2 || retrodex::nextSpeed(3) != 1) return 1;
  std::puts("ok");
}
