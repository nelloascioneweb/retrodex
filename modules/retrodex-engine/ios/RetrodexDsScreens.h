// Where the two screens of a DS game are, and the rules to move them: snapping
// and guide lines, sizes, never one over the other nor out of the phone,
// swapping, undo.
//
// The twin of android/.../com/mkxpz/gamepad/DsScreens.java, where the rules
// are explained; modules/retrodex-engine/test/pad checks that both give the
// same answers. Change them together. Plain C++: only for .mm files.
#pragma once
#ifdef __cplusplus

#include "RetrodexPadLayout.h"

namespace retrodex {

// Always 4:3, like the screens of the console.
struct DsRect {
  double x = 0, y = 0, w = 0;
  double h() const { return w * 0.75; }
  double right() const { return x + w; }
  double bottom() const { return y + h(); }
};

class DsScreens {
 public:
  static constexpr int kUpper = 0, kTouch = 1, kBoth = -1;
  // What resize answers.
  static constexpr int kDone = 0, kTooSmall = 1, kTooBig = 2, kNoRoom = 3;

  double width = 0, height = 0, unit = 1;
  bool guides = true, snap = true;
  std::vector<PadLine> lines;

  DsScreens() = default;
  // camera: bottom of the camera at the top of the screen; 0 = none.
  DsScreens(double width, double height, double unit, double camera)
      : width(width), height(height), unit(unit), camera_(camera) {}

  void setHome(int id, double x, double y, double w) { home_[id] = now_[id] = {x, y, w}; }
  const DsRect &get(int id) const { return now_[id]; }

  // ------------------------------------------------------------ saved text

  bool isHome() const { return home(kUpper) && home(kTouch); }

  std::string save() const {
    std::string s;
    for (int i = 0; i < 2; i++) {
      if (home(i)) continue;
      const DsRect &r = now_[i];
      char text[128];
      snprintf(text, sizeof text, "%s:%lld:%lld:%lld", name(i), round((r.x + r.w / 2) / width * kSteps),
               round((r.y + r.h() / 2) / height * kSteps), round(r.w / width * kSteps));
      if (!s.empty()) s += ";";
      s += text;
    }
    return s;
  }

  void load(const std::string &text) {
    toHome();
    std::stringstream parts(text);
    std::string part;
    while (std::getline(parts, part, ';')) {
      std::vector<std::string> f;
      std::stringstream fields(part);
      std::string field;
      while (std::getline(fields, field, ':')) f.push_back(field);
      int id = f.size() != 4 ? kBoth : f[0] == name(kUpper) ? kUpper : f[0] == name(kTouch) ? kTouch : kBoth;
      if (id == kBoth) continue;
      double cx, cy, cw;
      if (!number(f[1], cx) || !number(f[2], cy) || !number(f[3], cw)) {
        now_[id] = home_[id];
        continue;
      }
      cx = cx / kSteps * width;
      cy = cy / kSteps * height;
      double w = std::max(smallest(), std::min(widest(), cw / kSteps * width));
      now_[id] = inside({cx - w / 2, cy - w * 0.375, w});
    }
    if (meet(now_[kUpper], now_[kTouch])) toHome();
  }

  // ---------------------------------------------------------------- moving

  int pick(double x, double y, int picked) const {
    for (int i = 0; i < 2; i++) {
      int id = picked == kBoth ? 1 - i : i == 0 ? picked : 1 - picked;
      const DsRect &r = now_[id];
      if (onCorner(id, x, y) || (x >= r.x && x <= r.right() && y >= r.y && y <= r.bottom())) return id;
    }
    return kBoth;
  }

  bool onCorner(int id, double x, double y) const {
    const DsRect &r = now_[id];
    return std::fabs(x - r.right() + 12 * unit) < 22 * unit && std::fabs(y - r.bottom() + 12 * unit) < 22 * unit;
  }

  void begin(int id, bool corner) {
    moving_ = id;
    sizing_ = corner;
    start_ = good_ = now_[id];
    from_ = save();
    over_ = false;
    lines.clear();
  }

  bool isBad(int id) const { return over_ && moving_ == id; }

  void move(double dx, double dy) {
    lines.clear();
    DsRect r = start_;
    const DsRect o = now_[1 - moving_], h = home_[moving_];
    Stop sx, sy;
    if (sizing_) {
      double max = std::min(width - r.x, (height - r.y) / 0.75);
      r.w = std::max(start_.w + dx, (start_.h() + dy) / 0.75);
      r.w = std::max(std::min(smallest(), max), std::min(max, r.w));
      if (snap || guides) sx = nearest(r.w, max, {{o.w, r.x + o.w}, {h.w, r.x + h.w}, {max, r.x + max}});
      if (snap && sx.found) r.w = sx.to;
    } else {
      r.x += dx;
      r.y += dy;
      r = inside(r);
      if (snap || guides) {
        sx = nearest(r.x, width - r.w,
                     {{(width - r.w) / 2, width / 2}, {0, 0}, {width - r.w, width}, {o.x, o.x}, {o.right() - r.w, o.right()},
                      {o.x + (o.w - r.w) / 2, o.x + o.w / 2}, {o.right(), o.right()}, {o.x - r.w, o.x}, {h.x, h.x}});
        sy = nearest(r.y, height - r.h(),
                     {{0, 0}, {height - r.h(), height}, {o.y, o.y}, {o.bottom() - r.h(), o.bottom()},
                      {o.y + (o.h() - r.h()) / 2, o.y + o.h() / 2}, {o.bottom(), o.bottom()}, {o.y - r.h(), o.y},
                      {h.y, h.y}, {camera_, camera_}});
      }
      if (snap && sx.found) r.x = sx.to;
      if (snap && sy.found) r.y = sy.to;
    }
    if (guides && sx.found) lines.push_back({'v', sx.line, 0, 0, false});
    if (guides && sy.found) lines.push_back({'h', sy.line, 0, 0, false});
    now_[moving_] = r;
    over_ = meet(r, o);
    if (!over_) good_ = r;
  }

  bool end() {
    lines.clear();
    bool fine = !over_;
    if (over_) now_[moving_] = good_;
    remember(from_);
    moving_ = kBoth;
    over_ = false;
    return fine;
  }

  // ----------------------------------------------------------------- sizes

  int percent(int id) const {
    int i = id == kBoth ? kUpper : id;
    return (int)round(now_[i].w / home_[i].w * 100);
  }

  int resize(int id, int by) {
    std::string was = save();
    int i = id == kBoth ? kUpper : id;
    double f = (percent(id) + by) / 100.0 * home_[i].w / now_[i].w;
    const DsRect a = now_[i], b = id == kBoth ? now_[kTouch] : a;
    double left = std::min(a.x, b.x), top = std::min(a.y, b.y);
    double w = std::max(a.right(), b.right()) - left, h = std::max(a.bottom(), b.bottom()) - top;
    if (by < 0 && std::min(a.w, b.w) * f < smallest() - 0.001) return kTooSmall;
    if (by > 0) {
      f = std::min(f, std::min(width / w, height / h));
      if (f < 1.002) return kTooBig;
    }
    double x = std::max(0.0, std::min(width - w * f, left + w / 2 - w * f / 2));
    double y = std::max(0.0, std::min(height - h * f, top + h / 2 - h * f / 2));
    for (int k = 0; k < 2; k++)
      if (id == kBoth || id == k) now_[k] = inside({x + (now_[k].x - left) * f, y + (now_[k].y - top) * f, now_[k].w * f});
    if (meet(now_[kUpper], now_[kTouch])) {
      load(was);
      return kNoRoom;
    }
    remember(was);
    return kDone;
  }

  void flip() {
    std::string was = save();
    std::swap(now_[kUpper], now_[kTouch]);
    remember(was);
  }

  // -------------------------------------------------------- undo and reset

  bool canUndo() const { return !undo_.empty(); }

  void undo() {
    if (undo_.empty()) return;
    std::string was = undo_.back();
    undo_.pop_back();
    load(was);
  }

  void reset() {
    std::string was = save();
    toHome();
    remember(was);
  }

 private:
  struct Stop {
    double to = 0, line = 0;
    bool found = false;
  };
  static constexpr double kSteps = 100000;

  double camera_ = 0;
  DsRect home_[2], now_[2], start_, good_;
  std::deque<std::string> undo_;
  int moving_ = kBoth;
  bool sizing_ = false, over_ = false;
  std::string from_;

  static const char *name(int id) { return id == kUpper ? "upper" : "touch"; }
  static long long round(double v) { return (long long)std::floor(v + 0.5); }

  static bool number(const std::string &s, double &out) {
    if (s.empty() || s.size() > 7 || s.find_first_not_of("0123456789") != std::string::npos) return false;
    out = (double)strtoll(s.c_str(), nullptr, 10);
    return true;
  }

  bool home(int id) const {
    const DsRect &a = now_[id], &b = home_[id];
    return std::fabs(a.x - b.x) < 0.1 * unit && std::fabs(a.y - b.y) < 0.1 * unit && std::fabs(a.w - b.w) < 0.1 * unit;
  }

  void toHome() {
    now_[kUpper] = home_[kUpper];
    now_[kTouch] = home_[kTouch];
  }

  double widest() const { return std::min(width, height / 0.75); }
  double smallest() const { return std::min(std::min(width, height) * 0.3, std::min(home_[kUpper].w, home_[kTouch].w)); }

  DsRect inside(DsRect r) const {
    r.x = std::max(0.0, std::min(width - r.w, r.x));
    r.y = std::max(0.0, std::min(height - r.h(), r.y));
    return r;
  }

  bool meet(const DsRect &a, const DsRect &b) const {
    return std::min(a.right(), b.right()) - std::max(a.x, b.x) > unit &&
           std::min(a.bottom(), b.bottom()) - std::max(a.y, b.y) > unit;
  }

  Stop nearest(double v, double max, std::initializer_list<std::pair<double, double>> stops) const {
    Stop best;
    double d = 6 * unit;
    for (const auto &s : stops) {
      double e = std::fabs(v - s.first);
      if (s.first < -0.001 || s.first > max + 0.001 || e >= d) continue;
      d = e;
      best.to = s.first;
      best.line = s.second;
      best.found = true;
    }
    return best;
  }

  void remember(const std::string &was) {
    if (was == save()) return;
    undo_.push_back(was);
    if (undo_.size() > 50) undo_.pop_front();
  }
};

}  // namespace retrodex

#endif
