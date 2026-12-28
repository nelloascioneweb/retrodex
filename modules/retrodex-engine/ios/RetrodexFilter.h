/**
 * The picture filters of GBA and DS games on iPhone, Windows and Mac, worked
 * out by the processor. Android has the same ones on the graphics card, in
 * LibretroDroid (emulators/patches/libretrodroid/0006-xbrz-filter.patch): this
 * is that code, and must give the same picture.
 *
 * Each pixel of the game becomes k x k pixels; the caller then brings the
 * result to the size of the screen, softly.
 *
 * xBRZ: Copyright Zenju, Hyllian (MIT), DeSmuME team, bsnes contributors and
 * Splendide Imaginarius, GPLv3+. LCD and CRT: LibretroDroid by Filippo
 * Scognamiglio, GPLv3.
 */
#pragma once

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <string>
#include <vector>

namespace retrodex {

enum class Filter { None, Smooth, LCD, CRT };

/** The names in the player's settings, the same on every device. Anything else is no filter. */
inline Filter filterNamed(const std::string &name)
{
  return name == "smooth" ? Filter::Smooth : name == "lcd" ? Filter::LCD : name == "crt" ? Filter::CRT : Filter::None;
}

inline const char *filterName(Filter f)
{
  return f == Filter::Smooth ? "smooth" : f == Filter::LCD ? "lcd" : f == Filter::CRT ? "crt" : "none";
}

/** How many times to enlarge a picture [from] pixels wide shown over [to]. Rounded edges need no more than 4, as on Android. */
inline int filterScale(Filter f, int from, int to, int most)
{
  if (f == Filter::Smooth) return std::min(4, most);
  return std::max(2, std::min(most, from > 0 ? (to + from - 1) / from : 2));
}

/** One screen of the game: keeps what it needs between a frame and the next. */
class FilteredPicture {
 public:
  /**
   * Takes a frame: 0xXXRRGGBB, [pitch] pixels from a row to the next, [step]
   * pixels from one to the next (3 where the emulator already made each three
   * times as big: the middle one is the console's, the others are mixed). False when nothing changed since the last one.
   */
  bool take(Filter filter, const uint32_t *in, int w, int h, int pitch, int step, int k)
  {
    const bool same = filter == this->filter && w == this->w && h == this->h && k == this->k;
    if (!same) {
      this->filter = filter;
      this->w = w;
      this->h = h;
      this->k = k;
      wide = w + 2 * EDGE;
      src.assign((size_t)wide * (h + 2 * EDGE), 0);
      prepare();
    }
    row.resize(wide);
    int first = h, last = -1;
    for (int y = 0; y < h; y++) {
      const uint32_t *from = in + (size_t)(y * step + step / 2) * pitch + step / 2;
      for (int x = 0; x < w; x++) row[EDGE + x] = from[x * step] & 0xffffff;
      for (int e = 0; e < EDGE; e++) {
        row[e] = row[EDGE];
        row[EDGE + w + e] = row[EDGE + w - 1];
      }
      uint32_t *to = line(y);
      if (same && !memcmp(to, row.data(), wide * 4)) continue;
      memcpy(to, row.data(), wide * 4);
      first = std::min(first, y);
      last = y;
    }
    if (last < 0) return false;
    for (int e = 1; e <= EDGE; e++) {
      memcpy(line(-e), line(0), wide * 4);
      memcpy(line(h - 1 + e), line(h - 1), wide * 4);
    }
    // A pixel looks at two rows above and two below.
    from_ = same ? std::max(0, first - EDGE) : 0;
    to_ = same ? std::min(h, last + 1 + EDGE) : h;
    if (filter == Filter::Smooth) distances();
    return true;
  }

  int width() const { return w * k; }
  int height() const { return h * k; }
  /** The rows of the game that changed: the others stay as they are in [out]. */
  int from() const { return from_; }
  int to() const { return to_; }

  /** Draws the game's rows [y0, y1) in [out], width() x height(). Different rows can be drawn at the same time. */
  void draw(uint32_t *out, int y0, int y1) const
  {
    if (filter == Filter::Smooth) smooth(out, y0, y1);
    else lit(out, y0, y1);
  }

 private:
  static const int EDGE = 2;
  Filter filter = Filter::None;
  int w = 0, h = 0, k = 0, wide = 0, from_ = 0, to_ = 0;
  std::vector<uint32_t> src, row;
  /** For each pixel, how far it is from the one down and right, and the one at its right from the one below. */
  std::vector<float> down, up;
  /** Smooth: how much of the neighbour goes in each of the k x k pixels, for each corner and each of 5 lines. */
  std::vector<uint16_t> share;
  /** LCD and CRT: how far each of the k pixels looks towards the pixel before (less than 0) or after, of 256. */
  std::vector<int> place;
  /** LCD and CRT: how light each byte of the k rows becomes: c * (once + c * twice / 512), of 4096. */
  std::vector<int16_t> once, twice;

  uint32_t *line(int y) { return src.data() + (size_t)(y + EDGE) * wide; }
  const uint32_t *line(int y) const { return src.data() + (size_t)(y + EDGE) * wide; }

  static float distance(uint32_t a, uint32_t b)
  {
    if (a == b) return 0;
    const float r = ((int)(a >> 16 & 255) - (int)(b >> 16 & 255)) / 255.f;
    const float g = ((int)(a >> 8 & 255) - (int)(b >> 8 & 255)) / 255.f;
    const float l = ((int)(a & 255) - (int)(b & 255)) / 255.f;
    const float y = 0.2627f * r + 0.6780f * g + 0.0593f * l;
    const float cb = 0.5f / (1 - 0.0593f) * (l - y), cr = 0.5f / (1 - 0.2627f) * (r - y);
    return std::sqrt(y * y + cb * cb + cr * cr);
  }
  static bool alike(uint32_t a, uint32_t b) { return a == b || distance(a, b) < 30.f / 255; }

  void prepare()
  {
    if (filter == Filter::Smooth) {
      down.assign(src.size(), 0);
      up.assign(src.size(), 0);
      share.resize(4 * 5 * k * k);
      // The bottom right corner; the others are the same turned.
      for (int corner = 0; corner < 4; corner++)
        for (int kind = 0; kind < 5; kind++)
          for (int y = 0; y < k; y++)
            for (int x = 0; x < k; x++) {
              float px = (x + 0.5f) / k - 0.5f, py = (y + 0.5f) / k - 0.5f;
              for (int turn = 0; turn < corner; turn++) {
                const float t = px;
                px = py;
                py = -t;
              }
              share[((corner * 5 + kind) * k + y) * k + x] = (uint16_t)std::lround(256 * ratio(px, py, kind));
            }
      return;
    }
    // As in the shaders: weaker where there is little room for it.
    const float strength = ease((k - 2) / 4.f), light = filter == Filter::LCD ? 0.25f : 0.30f;
    const size_t bytes = (size_t)w * k * 4;
    place.resize(k);
    once.resize(bytes * k);
    twice.resize(bytes * k);
    for (int y = 0; y < k; y++) {
      const float at = (y + 0.5f) / k, cy = at * 2 - 1;
      place[y] = (int)std::lround(256 * ((filter == Filter::LCD ? 0.5f * (ease(at * k) + ease((at - 1) * k + 1)) : at) - 0.5f));
      for (size_t x = 0; x < bytes; x++) {
        const float cx = (x / 4 % k + 0.5f) / k * 2 - 1;
        const float mask = filter == Filter::LCD ? 1 - cx * cx - cy * cy : 1 - std::fabs(cy);
        once[y * bytes + x] = (int16_t)std::lround(4096 * (1 - strength + strength * (1 - light + 2 * light * mask)));
        twice[y * bytes + x] = (int16_t)std::lround(4096 * 512 / 255.f * strength * (0.1f - 0.3f * mask));
      }
    }
  }

  static float ease(float t)
  {
    t = std::min(1.f, std::max(0.f, t));
    return t * t * (3 - 2 * t);
  }

  /** kind: 0 only the corner, 1 a line at 45 degrees, 2 a shallow one, 3 a steep one, 4 both. */
  float ratio(float x, float y, int kind) const
  {
    const bool shallow = kind == 2 || kind == 4, steep = kind == 3 || kind == 4;
    const float oy = kind == 0 ? std::sqrt(0.5f) : shallow ? 0.25f : 0.5f;
    const float dx = 1 + shallow, dy = -1 - (float)steep;
    // How far from the line, in pixels of the result, and on which side.
    const float v = (x * -dy + (y - oy) * dx) / std::sqrt(dx * dx + dy * dy) * k;
    return ease(v * std::sqrt(0.5f) + 0.5f);
  }

  void distances()
  {
    for (int y = std::max(-EDGE, from_ - EDGE); y < std::min(h + EDGE - 1, to_ + EDGE); y++) {
      const uint32_t *a = line(y), *b = line(y + 1);
      float *d = &down[(size_t)(y + EDGE) * wide], *u = &up[(size_t)(y + EDGE) * wide];
      for (int x = 0; x < wide - 1; x++) {
        d[x] = distance(a[x], b[x + 1]);
        u[x] = distance(a[x + 1], b[x]);
      }
    }
  }

  /**
   * The four pixels around a corner, [p] the top left one: 0 nothing, 1 or 2
   * (clearly) when the line there goes up to the right, -1 or -2 when it goes down.
   */
  int edge(const uint32_t *p) const
  {
    const uint32_t a = p[0], b = p[1], c = p[wide], d = p[wide + 1];
    if ((a == b && c == d) || (a == c && b == d)) return 0;
    const size_t i = p - src.data();
    const float *u = &up[i], *n = &down[i];
    const float rising = u[-1] + u[-wide] + u[wide] + u[1] + 4 * u[0];
    const float falling = n[-1] + n[wide] + n[-wide] + n[1] + 4 * n[0];
    if (rising < falling) return 3.6f * rising < falling ? 2 : 1;
    if (falling < rising) return 3.6f * falling < rising ? -2 : -1;
    return 0;
  }

  static uint32_t blend(uint32_t a, uint32_t b, uint32_t part)
  {
    const uint32_t rb = (((a & 0xff00ff) * (256 - part) + (b & 0xff00ff) * part + 0x800080) >> 8) & 0xff00ff;
    const uint32_t g = (((a & 0xff00) * (256 - part) + (b & 0xff00) * part + 0x8000) >> 8) & 0xff00;
    return rb | g;
  }

  void smooth(uint32_t *out, int y0, int y1) const
  {
    const int across = w * k;
    // From the pixel, turned for each corner: bottom right, bottom left, top left, top right.
    const int turnX[4] = {1, wide, -1, -wide}, turnY[4] = {wide, -1, -wide, 1};
    const int cell[4] = {0, -1, -wide - 1, -wide};
    for (int y = y0; y < y1; y++)
      for (int x = 0; x < w; x++) {
        const uint32_t *p = line(y) + EDGE + x;
        const uint32_t e = *p;
        uint32_t *to = out + (size_t)y * k * across + x * k;
        int corner[4] = {0, 0, 0, 0};
        bool any = false;
        if ((e != p[1] || e != p[-1]) && (e != p[wide] || e != p[-wide]))
          for (int c = 0; c < 4; c++) {
            if (e == p[turnX[c]] || e == p[turnY[c]]) continue;
            // In the bottom right and top left corners the line goes up, in the others down.
            const int found = c & 1 ? -edge(p + cell[c]) : edge(p + cell[c]);
            if (found > 0) corner[c] = found, any = true;
          }
        for (int v = 0; v < k; v++) std::fill_n(to + v * across, k, e);
        if (!any) continue;
        // The order of the shader: each goes over the ones before.
        static const int order[4] = {0, 1, 3, 2};
        for (int n = 0; n < 4; n++) {
          const int c = order[n];
          if (!corner[c]) continue;
          const int X = turnX[c], Y = turnY[c];
          const uint32_t B = p[-Y], C = p[X - Y], D = p[-X], F = p[X], G = p[Y - X], H = p[Y], I = p[X + Y];
          int kind = 0;
          if (corner[c] == 2 ||
              !((corner[(c + 3) & 3] && !alike(e, G)) || (corner[(c + 1) & 3] && !alike(e, C)) ||
                (alike(G, H) && alike(H, I) && alike(I, F) && alike(F, C) && !alike(e, I)))) {
            const float fg = distance(F, G), hc = distance(H, C);
            const bool shallow = 2.2f * fg <= hc && e != G && D != G;
            const bool steep = 2.2f * hc <= fg && e != C && B != C;
            kind = 1 + shallow + 2 * steep;
          }
          // As near as each other: the shader takes the one above, or at the right.
          const float toF = distance(e, F), toH = distance(e, H);
          const uint32_t with = toF < toH || (toF == toH && (c == 0 || c == 3)) ? F : H;
          const uint16_t *part = &share[(c * 5 + kind) * k * k];
          for (int v = 0; v < k; v++)
            for (int u = 0; u < k; u++)
              if (const uint32_t s = part[v * k + u]) to[v * across + u] = blend(to[v * across + u], with, s);
        }
      }
  }

  /** A row of the game made k times as wide: between two pixels their mix, as the graphics card does. */
  void widen(int y, uint32_t *out) const
  {
    const uint32_t *p = line(y) + EDGE;
    for (int x = 0; x < w; x++)
      for (int u = 0; u < k; u++) {
        const int at = place[u];
        *out++ = at < 0 ? blend(p[x], p[x - 1], -at) : at ? blend(p[x], p[x + 1], at) : p[x];
      }
  }

  /**
   * [part] of [b] in [a], made lighter or darker. In 16 bits and 16 bytes at a
   * time (four pixels: every console's width is a multiple), so the compiler
   * does them together also when it builds for size, as for iPhone.
   */
  static void light(const uint8_t *__restrict a, const uint8_t *__restrict b, int part, const int16_t *__restrict one,
                    const int16_t *__restrict two, uint8_t *__restrict to, int count)
  {
    const uint16_t mine = (uint16_t)(256 - part), other = (uint16_t)part;
    auto byte = [&](int i) {
      const int16_t c = (int16_t)((uint16_t)(a[i] * mine + b[i] * other + 128) >> 8);
      const int16_t lifted = (int16_t)(c << 7);
      const int16_t much = (int16_t)(one[i] + (int16_t)((lifted * two[i]) >> 16));
      const int16_t now = (int16_t)((int16_t)(((lifted * much) >> 16) + 4) >> 3);
      const int16_t over = (int16_t)(now - 255);
      to[i] = (uint8_t)(now - (over & ~(over >> 15))); // at most 255, without a branch
    };
    int i = 0;
    for (; i + 16 <= count; i += 16) {
#ifdef __clang__
#pragma clang loop vectorize(enable)
#endif
      for (int n = 0; n < 16; n++) byte(i + n);
    }
    for (; i < count; i++) byte(i);
  }

  /** LCD and CRT: the rows and columns of an old screen. */
  void lit(uint32_t *out, int y0, int y1) const
  {
    const int across = w * k, bytes = across * 4;
    std::vector<uint32_t> above(across), here(across), below(across);
    widen(y0 - 1, above.data());
    widen(y0, here.data());
    for (int y = y0; y < y1; y++) {
      widen(y + 1, below.data());
      for (int v = 0; v < k; v++) {
        light((const uint8_t *)here.data(), (const uint8_t *)(place[v] < 0 ? above : below).data(), std::abs(place[v]),
              &once[(size_t)v * bytes], &twice[(size_t)v * bytes], (uint8_t *)(out + ((size_t)y * k + v) * across), bytes);
      }
      above.swap(here);
      here.swap(below);
    }
  }
};

} // namespace retrodex
