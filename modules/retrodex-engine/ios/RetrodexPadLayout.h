// Where the on-screen buttons are, and the rules to move them: snapping and
// guide lines, mirrored sides, sizes, no button over another one, undo.
//
// The twin of android/.../com/mkxpz/gamepad/PadLayout.java, where the rules
// are explained; modules/retrodex-engine/test/pad checks that both give the
// same answers. Change them together. Plain C++: only for .mm files.
#pragma once
#ifdef __cplusplus

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <deque>
#include <map>
#include <sstream>
#include <string>
#include <utility>
#include <vector>

namespace retrodex {

using Ids = std::vector<std::string>;

struct PadKey {
  std::string id;
  bool round;
  double homeX, homeY, homeW, homeH;
  double x, y, w, h;  // centre and size
  int size = 100;     // percent

  PadKey(std::string id, double left, double top, double w, double h, bool round)
      : id(std::move(id)), round(round), homeX(left + w / 2), homeY(top + h / 2), homeW(w), homeH(h),
        x(homeX), y(homeY), w(w), h(h) {}

  void resize(int percent) {
    size = percent;
    w = homeW * percent / 100;
    h = homeH * percent / 100;
  }
  void toHome() {
    resize(100);
    x = homeX;
    y = homeY;
  }
};

// 'v' at x = a, 'h' at y = a, 'd' from a to b at height c.
struct PadLine {
  char type;
  double a, b, c;
  bool dashed;
};

struct PadBox {
  double left = 1e9, top = 1e9, right = -1e9, bottom = -1e9;
  double x() const { return (left + right) / 2; }
  double y() const { return (top + bottom) / 2; }
  double w() const { return right - left; }
  double h() const { return bottom - top; }
  void take(double x, double y, double w, double h) {
    left = std::min(left, x - w / 2);
    right = std::max(right, x + w / 2);
    top = std::min(top, y - h / 2);
    bottom = std::max(bottom, y + h / 2);
  }
};

class PadLayout {
 public:
  static constexpr int kMinSize = 60, kMaxSize = 180;

  double width = 0, height = 0, unit = 1;
  std::vector<PadKey> keys;
  std::vector<PadLine> lines;
  bool guides = true, snap = true, mirror = false, group = true;

  PadLayout() = default;
  PadLayout(double width, double height, double unit) : width(width), height(height), unit(unit) {}

  static bool has(const Ids &ids, const std::string &id) { return std::find(ids.begin(), ids.end(), id) != ids.end(); }

  void add(const std::string &id, double x, double y, double w, double h, bool round) {
    keys.emplace_back(id, x, y, w, h, round);
  }

  void setMenu(double x, double y, double w, double h) {
    menu_ = true;
    menuLeft_ = x;
    menuTop_ = y;
    menuRight_ = x + w;
    menuBottom_ = y + h;
  }

  PadKey *key(const std::string &id) {
    for (PadKey &k : keys)
      if (k.id == id) return &k;
    return nullptr;
  }

  // ------------------------------------------------------------ saved text

  // Every button (ids = null) or these ones are where the app puts them.
  bool isHome(const Ids *ids = nullptr) const {
    for (const PadKey &k : keys)
      if ((!ids || has(*ids, k.id)) && !home(k)) return false;
    return true;
  }

  std::string save() const {
    std::string s;
    for (const PadKey &k : keys) {
      if (home(k)) continue;
      bool r = k.x > width / 2, b = k.y > height / 2;
      char text[128];
      snprintf(text, sizeof text, "%s:%d:%d:%lld:%lld:%d", k.id.c_str(), r, b, hundredths(r ? width - k.x : k.x),
               hundredths(b ? height - k.y : k.y), k.size);
      if (!s.empty()) s += ";";
      s += text;
    }
    return s;
  }

  void load(const std::string &text) {
    for (PadKey &k : keys) k.toHome();
    std::stringstream parts(text);
    std::string part;
    while (std::getline(parts, part, ';')) {
      std::vector<std::string> f;
      std::stringstream fields(part);
      std::string field;
      while (std::getline(fields, field, ':')) f.push_back(field);
      PadKey *k = f.size() == 6 ? key(f[0]) : nullptr;
      long long dx, dy, size;
      if (!k || !number(f[3], dx) || !number(f[4], dy) || !number(f[5], size)) continue;
      if (size < kMinSize || size > kMaxSize) continue;
      k->resize((int)size);
      k->x = f[1] == "1" ? width - dx * unit / 100 : dx * unit / 100;
      k->y = f[2] == "1" ? height - dy * unit / 100 : dy * unit / 100;
      k->x = inside(k->x, k->w / 2, width);
      k->y = inside(k->y, k->h / 2, height);
    }
  }

  // ---------------------------------------------------------------- groups

  Ids groupOf(const std::string &id) {
    Ids g = face();
    return group && has(g, id) ? g : Ids{id};
  }

  // Empty = no button at the other side.
  Ids twinOf(const Ids &ids) {
    const std::string &id = ids[0];
    std::string t;
    if (id == "L") t = "R";
    else if (id == "R") t = "L";
    else if (id == "SELECT") t = "START";
    else if (id == "START") t = "SELECT";
    else if (id == "SAVE") t = "LOAD";
    else if (id == "LOAD") t = "SAVE";
    else if (id == "+") return face();
    else if (ids.size() > 1) t = "+";
    return t.empty() || !key(t) ? Ids{} : Ids{t};
  }

  PadBox box(const Ids &ids) const {
    PadBox b;
    for (const PadKey &k : keys)
      if (has(ids, k.id)) b.take(k.x, k.y, k.w, k.h);
    return b;
  }

  // Empty = nothing within reach.
  std::string pick(double x, double y) const {
    const PadKey *best = nullptr;
    double d = 12 * unit;
    for (const PadKey &k : keys) {
      double dx = std::max(0.0, std::fabs(x - k.x) - k.w / 2), dy = std::max(0.0, std::fabs(y - k.y) - k.h / 2);
      double e = std::sqrt(dx * dx + dy * dy);
      if (e < d || (best && e == d && k.w < best->w)) {
        d = e;
        best = &k;
      }
    }
    return best ? best->id : "";
  }

  // -------------------------------------------------------------- overlaps

  Ids clashes() const {
    Ids all;
    for (size_t i = 0; i < keys.size(); i++) {
      const PadKey &a = keys[i];
      if (menu_ && a.x + a.w / 2 > menuLeft_ && a.x - a.w / 2 < menuRight_ && a.y + a.h / 2 > menuTop_ && a.y - a.h / 2 < menuBottom_)
        all.push_back(a.id + "|MENU");
      for (size_t j = i + 1; j < keys.size(); j++)
        if (over(a, keys[j])) all.push_back(a.id + "|" + keys[j].id);
    }
    return all;
  }

  // ---------------------------------------------------------------- moving

  Ids begin(const std::string &id) {
    moving_ = groupOf(id);
    twin_ = mirror ? twinOf(moving_) : Ids{};
    start_ = box(moving_);
    before_ = clashes();
    from_ = save();
    good_ = places();
    over_.clear();
    lines.clear();
    return moving_;
  }

  PadBox startBox() const { return start_; }

  bool isBad(const std::string &id) const { return !over_.empty() && (has(moving_, id) || has(twin_, id)); }

  void move(double x, double y) {
    lines.clear();
    double hw = start_.w() / 2, hh = start_.h() / 2;
    x = inside(x, hw, width);
    y = inside(y, hh, height);
    if (guides || snap) {
      std::vector<Stop> xs, ys;
      Ids other = twinOf(moving_);
      if (twin_.empty() && !other.empty()) {
        PadBox b = box(other);
        xs.push_back({width - b.x(), 0, 'm', b, 3 * unit});
        ys.push_back({b.y(), 0, 'a', b, 3 * unit});
      }
      Ids done = moving_;
      done.insert(done.end(), twin_.begin(), twin_.end());
      for (const PadKey &k : keys) {
        if (has(done, k.id)) continue;
        Ids g = groupOf(k.id);
        done.insert(done.end(), g.begin(), g.end());
        PadBox b = box(g);
        xs.push_back({b.x(), 0, 'a', b, 0});
        xs.push_back({b.left, -hw, 'a', b, 0});
        xs.push_back({b.right, hw, 'a', b, 0});
        ys.push_back({b.y(), 0, 'a', b, 0});
        ys.push_back({b.top, -hh, 'a', b, 0});
        ys.push_back({b.bottom, hh, 'a', b, 0});
      }
      PadBox home;
      for (const PadKey &k : keys)
        if (has(moving_, k.id)) home.take(k.homeX, k.homeY, k.homeW, k.homeH);
      xs.push_back({width / 2, 0, 'c', home, 0});
      xs.push_back({home.x(), 0, 'o', home, 0});
      ys.push_back({home.y(), 0, 'o', home, 0});
      const Stop *sx = nearest(x, xs, hw, width), *sy = nearest(y, ys, hh, height);
      if (snap) {
        if (sx) x = sx->at - sx->offset;
        if (sy) y = sy->at - sy->offset;
      }
      if (guides) {
        if (sx && sx->kind == 'm') {
          lines.push_back({'v', width / 2, 0, 0, true});
          lines.push_back(distance(sx->box.left, sx->box.right, sx->box.y()));
          lines.push_back(distance(x - hw, x + hw, y));
        } else if (sx) {
          lines.push_back({'v', sx->at, 0, 0, sx->kind == 'o'});
        }
        if (sy) lines.push_back({'h', sy->at, 0, 0, sy->kind == 'o'});
      }
    }
    PadBox b = box(moving_);
    shift(moving_, x - b.x(), y - b.y());
    if (!twin_.empty()) {
      PadBox t = box(twin_);
      shift(twin_, inside(width - x, t.w() / 2, width) - t.x(), inside(y, t.h() / 2, height) - t.y());
      if (guides) lines.push_back({'v', width / 2, 0, 0, true});
    }
    over_ = newClash(before_);
    if (over_.empty()) good_ = places();
  }

  // The pair it was left over ("id|id", back to the last free place), or empty.
  std::string end() {
    lines.clear();
    std::string clash = over_;
    if (!clash.empty())
      for (PadKey &k : keys) {
        k.x = good_[k.id].first;
        k.y = good_[k.id].second;
      }
    remember(from_);
    moving_.clear();
    twin_.clear();
    over_.clear();
    return clash;
  }

  // ----------------------------------------------------------------- sizes

  // The pair with no room between (nothing changes), or empty.
  std::string resize(const Ids *ids, int percent) {
    std::string was = save();
    Ids had = clashes();
    std::vector<Ids> list;
    if (ids) {
      list.push_back(*ids);
      if (mirror && !twinOf(*ids).empty()) list.push_back(twinOf(*ids));
    } else {
      Ids done;
      for (const PadKey &k : keys)
        if (!has(done, k.id)) {
          list.push_back(groupOf(k.id));
          done.insert(done.end(), list.back().begin(), list.back().end());
        }
    }
    for (const Ids &g : list) {
      PadBox b = box(g);
      for (PadKey &k : keys)
        if (has(g, k.id)) {
          int size = std::max(kMinSize, std::min(kMaxSize, k.size + percent));
          double f = (double)size / k.size;
          k.resize(size);
          k.x = b.x() + (k.x - b.x()) * f;
          k.y = b.y() + (k.y - b.y()) * f;
        }
      push(g, 0, 0);
      // Buttons parted before and joined again can be wider than the screen.
      for (PadKey &k : keys)
        if (has(g, k.id)) {
          k.x = inside(k.x, k.w / 2, width);
          k.y = inside(k.y, k.h / 2, height);
        }
    }
    std::string clash = newClash(had);
    for (int i = 0; !ids && !clash.empty() && i < 120; i++) {
      apart(clash);
      clash = newClash(had);
    }
    if (!clash.empty()) {
      load(was);
      return clash;
    }
    remember(was);
    return "";
  }

  // -------------------------------------------------------- undo and reset

  bool canUndo() const { return !undo_.empty(); }

  void undo() {
    if (undo_.empty()) return;
    std::string was = undo_.back();
    undo_.pop_back();
    load(was);
  }

  // False when another button is there now (nothing changes).
  bool reset(const Ids *ids) {
    std::string was = save();
    Ids had = clashes();
    for (PadKey &k : keys)
      if (!ids || has(*ids, k.id)) k.toHome();
    if (ids && !newClash(had).empty()) {
      load(was);
      return false;
    }
    remember(was);
    return true;
  }

 private:
  struct Stop {
    double at, offset;
    char kind;  // 'm' mirrored, 'a' aligned, 'c' middle, 'o' where the app puts it
    PadBox box;
    double near;
  };

  bool menu_ = false;
  double menuLeft_ = 0, menuTop_ = 0, menuRight_ = 0, menuBottom_ = 0;
  std::deque<std::string> undo_;
  Ids moving_, twin_, before_;
  PadBox start_;
  std::map<std::string, std::pair<double, double>> good_;
  std::string over_, from_;

  long long hundredths(double v) const { return (long long)std::floor(v / unit * 100 + 0.5); }

  static bool number(const std::string &s, long long &out) {
    char *end = nullptr;
    out = strtoll(s.c_str(), &end, 10);
    return !s.empty() && s.size() < 10 && *end == 0;
  }

  bool home(const PadKey &k) const {
    return k.size == 100 && std::fabs(k.x - k.homeX) < 0.02 * unit && std::fabs(k.y - k.homeY) < 0.02 * unit;
  }

  double inside(double v, double half, double max) const {
    double m = half + 3 * unit;
    return std::max(m, std::min(max - m, v));
  }

  Ids face() {
    Ids g;
    for (const char *f : {"A", "B", "X", "Y"})
      if (key(f)) g.push_back(f);
    return g;
  }

  void shift(const Ids &ids, double dx, double dy) {
    for (PadKey &k : keys)
      if (has(ids, k.id)) {
        k.x += dx;
        k.y += dy;
      }
  }

  bool over(const PadKey &a, const PadKey &b) const {
    double dx = std::fabs(a.x - b.x), dy = std::fabs(a.y - b.y);
    if (a.round && b.round) return std::sqrt(dx * dx + dy * dy) < (a.w + b.w) / 2 - 2 * unit;
    // The d-pad is a cross: its corners are free.
    if (a.id == "+" || b.id == "+") {
      const PadKey &pad = a.id == "+" ? a : b, &k = a.id == "+" ? b : a;
      return touch(dx, dy, pad.w, pad.h / 3, k) || touch(dx, dy, pad.w / 3, pad.h, k);
    }
    return touch(dx, dy, a.w, a.h, b);
  }

  bool touch(double dx, double dy, double w, double h, const PadKey &k) const {
    return dx < (w + k.w) / 2 - unit && dy < (h + k.h) / 2 - unit;
  }

  std::string newClash(const Ids &had) const {
    for (const std::string &c : clashes())
      if (!has(had, c)) return c;
    return "";
  }

  std::map<std::string, std::pair<double, double>> places() const {
    std::map<std::string, std::pair<double, double>> p;
    for (const PadKey &k : keys) p[k.id] = {k.x, k.y};
    return p;
  }

  const Stop *nearest(double v, const std::vector<Stop> &stops, double half, double max) const {
    const Stop *best = nullptr;
    double d = 6 * unit;
    for (const Stop &s : stops) {
      double to = s.at - s.offset;
      if (std::fabs(inside(to, half, max) - to) > 0.001) continue;  // not reachable
      double e = std::fabs(v - to);
      // The other side counts a little more than the rest.
      if (e < 6 * unit && e - s.near < d - 0.25 * unit) {
        d = e - s.near;
        best = &s;
      }
    }
    return best;
  }

  PadLine distance(double left, double right, double y) const {
    return (left + right) / 2 < width / 2 ? PadLine{'d', 0, left, y, false} : PadLine{'d', width, right, y, false};
  }

  void apart(const std::string &pair) {
    size_t bar = pair.find('|');
    PadKey a = *key(pair.substr(0, bar));
    PadKey *b = key(pair.substr(bar + 1));
    double bx = b ? b->x : (menuLeft_ + menuRight_) / 2, by = b ? b->y : (menuTop_ + menuBottom_) / 2;
    double bw = b ? b->w : menuRight_ - menuLeft_, bh = b ? b->h : menuBottom_ - menuTop_;
    double ox = (a.w + bw) / 2 - std::fabs(a.x - bx), oy = (a.h + bh) / 2 - std::fabs(a.y - by);
    double dx = ox < oy ? (a.x < bx ? -unit : unit) : 0, dy = ox < oy ? 0 : (a.y < by ? -unit : unit);
    push(groupOf(a.id), dx, dy);
    if (b) push(groupOf(b->id), -dx, -dy);
  }

  // Moves a group, inside the screen.
  void push(const Ids &g, double dx, double dy) {
    PadBox b = box(g);
    shift(g, inside(b.x() + dx, b.w() / 2, width) - b.x(), inside(b.y() + dy, b.h() / 2, height) - b.y());
  }

  void remember(const std::string &was) {
    if (was == save()) return;
    undo_.push_back(was);
    if (undo_.size() > 50) undo_.pop_front();
  }
};

}  // namespace retrodex

#endif
