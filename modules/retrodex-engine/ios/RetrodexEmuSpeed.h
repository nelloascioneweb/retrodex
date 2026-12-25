/**
 * GBA and DS games faster than the console (2x, 3x), on iPhone, Windows and
 * Mac: how long a frame lasts, and the sound that goes with it. Android has the
 * same rules in emulators/patches/libretrodroid/0004-faster-games.patch.
 *
 * A device that cannot reach the speed asked for goes as fast as it can: the
 * sound follows it instead of breaking up. At 1x nothing changes.
 */
#pragma once

#include <algorithm>
#include <cstddef>
#include <cstdint>

namespace retrodex {

static const int kMaxSpeed = 3;

inline int nextSpeed(int speed) { return speed % kMaxSpeed + 1; }

/** How long the sound that waits lasts, in seconds of the clock. */
inline double soundWaiting(size_t frames, double rate, int speed) { return (double)frames / (rate * speed); }

/**
 * How long a frame lasts, in seconds. With sound, a little less when little of
 * it waits and more when there is too much, so it never stops or lags behind.
 */
inline double frameSeconds(double fps, int speed, bool sound, size_t waitingFrames, double rate)
{
  const double seconds = 1 / (fps * speed);
  if (!sound) return seconds;
  const double waiting = soundWaiting(waitingFrames, rate, speed);
  return waiting < 0.03 ? seconds * 0.98 : waiting > 0.12 ? seconds * 1.05 : seconds;
}

/** Reads the ring of the sound (stereo, a power of two of frames). Sound thread only. */
class SpeedSound {
 public:
  /**
   * Gives [count] frames to put(i, left, right), silence when the ring is
   * empty; answers how many frames of the ring were used.
   */
  template <class Put>
  size_t read(const int16_t *ring, size_t size, size_t from, size_t available, double rate, int speed, size_t count, Put put)
  {
    size_t used = 0, i = 0;
    // Back to normal: what waited for a faster game would be a delay now.
    const size_t enough = (size_t)(rate * 0.06);
    if (speed < last && available > enough * speed) used = available - enough * speed;
    last = speed;
    if (speed <= 1) {
      part = 0;
      for (; i < count && used < available; i++, used++) {
        const int16_t *s = &ring[((from + used) & (size - 1)) * 2];
        put(i, s[0], s[1]);
      }
    } else {
      // Less than 30 ms left: the device does not keep up, the sound slows down with it.
      const double keeps = soundWaiting(available - used, rate, speed) / 0.03;
      const double step = std::max(1.0, speed * std::min(1.0, keeps));
      for (; i < count; i++) {
        const size_t n = (size_t)(part + step);
        if (used + n > available) break;
        int left = 0, right = 0;
        for (size_t k = 0; k < n; k++) {
          const int16_t *s = &ring[((from + used + k) & (size - 1)) * 2];
          left += s[0];
          right += s[1];
        }
        put(i, (int16_t)(left / (int)n), (int16_t)(right / (int)n));
        used += n;
        part += step - (double)n;
      }
    }
    for (; i < count; i++) put(i, 0, 0);
    return used;
  }

 private:
  int last = 1;
  double part = 0; // what is left of a frame between two answers
};

} // namespace retrodex
