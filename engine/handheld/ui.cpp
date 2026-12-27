#include "ui.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>

#define STB_TRUETYPE_IMPLEMENTATION
#define STBTT_STATIC
#include <stb_truetype.h>
#define STB_IMAGE_IMPLEMENTATION
#define STB_IMAGE_STATIC
#define STBI_ONLY_PNG
#include <stb_image.h>
#define STB_IMAGE_WRITE_IMPLEMENTATION
#define STB_IMAGE_WRITE_STATIC
#define STBI_WRITE_NO_STDIO
#include <stb_image_write.h>

static stbtt_fontinfo gFont;

bool Ui::open(SDL_Renderer *r, const std::string &dir) {
  renderer = r;
  SDL_RWops *f = SDL_RWFromFile((dir + "font.ttf").c_str(), "rb");
  if (!f) return false;
  font.resize((size_t)std::max<Sint64>(0, SDL_RWsize(f)));
  bool ok = !font.empty() && SDL_RWread(f, font.data(), 1, font.size()) == font.size();
  SDL_RWclose(f);
  return ok && stbtt_InitFont(&gFont, font.data(), 0);
}

int Ui::unit(int height, int width) const { return std::max(8, std::min(height / 28, width / 36)); }

static std::vector<int> codes(const std::string &s) {
  std::vector<int> out;
  for (size_t i = 0; i < s.size();) {
    unsigned char c = s[i++];
    int n = c >= 0xf0 ? 3 : c >= 0xe0 ? 2 : c >= 0xc0 ? 1 : 0;
    int code = n == 3 ? c & 7 : n == 2 ? c & 15 : n == 1 ? c & 31 : c;
    while (n-- > 0 && i < s.size()) code = code << 6 | (s[i++] & 63);
    // Not in the font: the plain apostrophe is.
    if (code == 0x2019 && !stbtt_FindGlyphIndex(&gFont, code)) code = '\'';
    out.push_back(code);
  }
  return out;
}

const Ui::Line &Ui::line(const std::string &s, int size) {
  Line &l = lines[{s, size}];
  l.used = ++turn;
  if (l.texture || s.empty()) return l;
  const float scale = stbtt_ScaleForPixelHeight(&gFont, size * 1.25f);
  int ascent, descent, gap;
  stbtt_GetFontVMetrics(&gFont, &ascent, &descent, &gap);
  const std::vector<int> text = codes(s);
  float x = 0;
  for (int c : text) {
    int advance, side;
    stbtt_GetCodepointHMetrics(&gFont, c, &advance, &side);
    x += advance * scale;
  }
  l.w = (int)x + 2;
  l.h = (int)((ascent - descent) * scale) + 2;
  std::vector<uint32_t> pixels((size_t)l.w * l.h, 0x00ffffff);
  x = 0;
  for (int c : text) {
    int advance, side, w, h, ox, oy;
    stbtt_GetCodepointHMetrics(&gFont, c, &advance, &side);
    unsigned char *bits = stbtt_GetCodepointBitmap(&gFont, 0, scale, c, &w, &h, &ox, &oy);
    const int left = (int)(x + 0.5f) + ox, top = (int)(ascent * scale) + oy;
    for (int j = 0; bits && j < h; j++)
      for (int i = 0; i < w; i++) {
        const int px = left + i, py = top + j;
        if (px < 0 || py < 0 || px >= l.w || py >= l.h) continue;
        uint32_t &p = pixels[(size_t)py * l.w + px];
        p = std::max<uint32_t>(p >> 24, bits[j * w + i]) << 24 | 0xffffff;
      }
    stbtt_FreeBitmap(bits, nullptr);
    x += advance * scale;
  }
  l.texture = SDL_CreateTexture(renderer, SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_STATIC, l.w, l.h);
  SDL_UpdateTexture(l.texture, nullptr, pixels.data(), l.w * 4);
  SDL_SetTextureBlendMode(l.texture, SDL_BLENDMODE_BLEND);
  // While the window changes size every line is made again and again.
  if (lines.size() > 200)
    for (auto it = lines.begin(); it != lines.end();) {
      if (it->second.used + 100 < turn) {
        SDL_DestroyTexture(it->second.texture);
        it = lines.erase(it);
      } else ++it;
    }
  return l;
}

int Ui::width(const std::string &s, int size) { return line(s, size).w; }

void Ui::text(const std::string &s, int x, int y, int size, uint32_t color, Align align, int room) {
  const Line &l = line(s, size);
  if (!l.texture) return;
  const double k = room > 0 && l.w > room ? (double)room / l.w : 1;
  SDL_Rect r = {x, 0, (int)(l.w * k), (int)(l.h * k)};
  if (align == Center) r.x -= r.w / 2;
  if (align == Right) r.x -= r.w;
  r.y = y - r.h / 2;
  SDL_SetTextureColorMod(l.texture, color >> 16 & 255, color >> 8 & 255, color & 255);
  SDL_RenderCopy(renderer, l.texture, nullptr, &r);
}

void Ui::fill(SDL_Rect r, uint32_t color) {
  SDL_SetRenderDrawColor(renderer, color >> 16 & 255, color >> 8 & 255, color & 255, 255);
  SDL_RenderFillRect(renderer, &r);
}

/** A box with its corners cut, as the pixel drawings of the app. */
void Ui::panel(SDL_Rect r, uint32_t color, uint32_t border) {
  const int b = std::max(2, std::min(r.h, r.w) / 60 + 1);
  fill({r.x + b, r.y, r.w - 2 * b, r.h}, border);
  fill({r.x, r.y + b, r.w, r.h - 2 * b}, border);
  fill({r.x + b, r.y + b, r.w - 2 * b, r.h - 2 * b}, color);
}

void Ui::tint(SDL_Rect r, uint32_t color, int alpha) {
  SDL_SetRenderDrawColor(renderer, color >> 16 & 255, color >> 8 & 255, color & 255, (Uint8)alpha);
  SDL_RenderFillRect(renderer, &r);
}

void Ui::glass(SDL_Rect r, uint32_t color, int alpha, uint32_t border) {
  const int b = std::max(2, r.h / 100);
  tint({r.x + b, r.y + b, r.w - 2 * b, r.h - 2 * b}, color, alpha);
  fill({r.x + b, r.y, r.w - 2 * b, b}, border);
  fill({r.x + b, r.y + r.h - b, r.w - 2 * b, b}, border);
  fill({r.x, r.y + b, b, r.h - 2 * b}, border);
  fill({r.x + r.w - b, r.y + b, b, r.h - 2 * b}, border);
}

void Ui::cap(SDL_Rect r, uint32_t color, uint32_t edge) {
  const int round = std::max(1, r.h / 4), low = std::max(1, r.h / 10);
  for (int i = 0; i < r.h; i++) {
    const int d = std::min(i, r.h - 1 - i);
    const double left = round - d - 0.5;
    const int cut = d < round ? (int)(round - std::sqrt(round * round - left * left) + 0.5) : 0;
    fill({r.x + cut, r.y + i, r.w - 2 * cut, 1}, i >= r.h - low ? edge : color);
  }
}

SDL_Texture *Ui::picture(const std::vector<uint8_t> &png, int &w, int &h) {
  int channels;
  uint8_t *rgba = stbi_load_from_memory(png.data(), (int)png.size(), &w, &h, &channels, 4);
  if (!rgba) return nullptr;
  SDL_Texture *out = SDL_CreateTexture(renderer, SDL_PIXELFORMAT_RGBA32, SDL_TEXTUREACCESS_STATIC, w, h);
  if (out) {
    SDL_UpdateTexture(out, nullptr, rgba, w * 4);
    SDL_SetTextureScaleMode(out, SDL_ScaleModeLinear);
  }
  stbi_image_free(rgba);
  return out;
}

std::string Ui::keyName(SDL_Scancode key) {
  const char *name = SDL_GetKeyName(SDL_GetKeyFromScancode(key));
  return name && *name ? name : SDL_GetScancodeName(key);
}

std::vector<uint8_t> Ui::png(const std::vector<uint32_t> &argb, int w, int h, int max) {
  std::vector<uint8_t> out;
  if (w <= 0 || h <= 0 || argb.size() < (size_t)w * h) return out;
  const double k = std::max(1.0, (double)std::max(w, h) / max);
  const int ow = std::max(1, (int)(w / k)), oh = std::max(1, (int)(h / k));
  std::vector<uint8_t> rgb((size_t)ow * oh * 3);
  for (int y = 0; y < oh; y++)
    for (int x = 0; x < ow; x++) {
      const uint32_t p = argb[(size_t)std::min(h - 1, (int)(y * k)) * w + std::min(w - 1, (int)(x * k))];
      uint8_t *q = &rgb[((size_t)y * ow + x) * 3];
      q[0] = p >> 16;
      q[1] = p >> 8;
      q[2] = p;
    }
  stbi_write_png_to_func(
      [](void *to, void *data, int size) {
        auto *v = (std::vector<uint8_t> *)to;
        v->insert(v->end(), (uint8_t *)data, (uint8_t *)data + size);
      },
      &out, ow, oh, 3, rgb.data(), ow * 3);
  return out;
}
