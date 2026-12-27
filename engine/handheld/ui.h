/* Texts, boxes and pictures of the menu, with the app's own font. */
#pragma once
#include <SDL.h>

#include <map>
#include <string>
#include <vector>

class Ui {
 public:
  enum Align { Left, Center, Right };

  bool open(SDL_Renderer *renderer, const std::string &dir);
  /** Height of a line of text that suits a window of this size. */
  int unit(int height, int width) const;
  int width(const std::string &text, int size);
  /** Centred in height on [y]; made smaller when it is wider than [room]. */
  void text(const std::string &text, int x, int y, int size, uint32_t color, Align align, int room = 0);
  void fill(SDL_Rect r, uint32_t color);
  void panel(SDL_Rect r, uint32_t color, uint32_t border);
  /** A see-through box: [alpha] 0 to 255. */
  void tint(SDL_Rect r, uint32_t color, int alpha);
  void glass(SDL_Rect r, uint32_t color, int alpha, uint32_t border);
  /** A key of the keyboard, or a button: round corners and a lower edge. */
  void cap(SDL_Rect r, uint32_t color, uint32_t edge);
  SDL_Texture *picture(const std::vector<uint8_t> &png, int &w, int &h);
  /** What is written on that key of this keyboard. */
  static std::string keyName(SDL_Scancode key);
  /** ARGB pixels to PNG, at most [max] on the longest side. */
  static std::vector<uint8_t> png(const std::vector<uint32_t> &argb, int w, int h, int max);

 private:
  struct Line {
    SDL_Texture *texture = nullptr;
    int w = 0, h = 0;
    uint32_t used = 0;
  };
  const Line &line(const std::string &text, int size);

  SDL_Renderer *renderer = nullptr;
  std::vector<uint8_t> font;
  std::map<std::pair<std::string, int>, Line> lines;
  uint32_t turn = 0;
};
