// Where the two screens of a DS game are, and the rules to move them: snapping
// and guide lines, symmetry, sizes, never one over the other nor out of the
// phone, swapping, undo. Also the one picture of another game played with the
// phone upright: the same rules, without a second screen.
//
// The twin of android/.../com/mkxpz/gamepad/DsScreens.java, where the rules
// are explained; modules/retrodex-engine/test/pad checks that both give the
// same answers. Change them together. Plain C++: only for .mm files.
#pragma once
#ifdef __cplusplus

#include "RetrodexPadLayout.h"

namespace retrodex {

// 4:3, like the screens of the console; the picture of another game has the
// shape of that game (height of a picture one wide).
struct DsRect {
  double x = 0, y = 0, w = 0, shape = 0.75;
  double h() const { return w * shape; }
  double right() const { return x + w; }
  double bottom() const { return y + h(); }
};

class DsScreens {
 public:
  static constexpr int kUpper = 0, kTouch = 1, kBoth = -1;
  // What resize answers.
  static constexpr int kDone = 0, kTooSmall = 1, kTooBig = 2, kNoRoom = 3;

  double width = 0, height = 0, unit = 1;
  // 2, or 1 for the picture of a game that has only one.
  int count = 2;
  bool guides = true, snap = true;
  std::vector<PadLine> lines;

  DsScreens() = default;
  // camera: bottom of the camera at the top of the screen; 0 = none.
  DsScreens(double width, double height, double unit, double camera)
      : width(width), height(height), unit(unit), camera_(camera) {}

  // One picture (kUpper), `shape` high for one of width.
  static DsScreens one(double width, double height, double unit, double camera, double shape) {
    DsScreens s(width, height, unit, camera);
    s.count = 1;
    s.shape_ = shape;
    return s;
  }

  // Top of L and R with the phone upright, from its bottom, in 380ths of its width.
  static constexpr double kButtons = 196;

  // The one picture of a game played with the phone upright, where the app
  // puts it: in the middle of the room between the camera and the buttons, as
  // wide as the phone when that room is high enough (on a tablet it is not),
  // and never so small that it cannot be seen.
  static DsScreens upright(double width, double height, double camera, double shape) {
    double unit = width / 380, room = height - camera - kButtons * unit;
    double w = std::min(width, std::max(room, height * 0.3) / shape);
    DsScreens s = one(width, height, unit, camera, shape);
    s.setHome(kUpper, (width - w) / 2, camera + std::max(0.0, (room - w * shape) / 2), w);
    return s;
  }

  void setHome(int id, double x, double y, double w) { home_[id] = now_[id] = {x, y, w, shape_}; }
  const DsRect &get(int id) const { return now_[id]; }

  // ------------------------------------------------------------ saved text

  bool isHome() const { return home(kUpper) && (count == 1 || home(kTouch)); }

  std::string save() const {
    std::string s;
    for (int i = 0; i < count; i++) {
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
      if (id == kBoth || id >= count) continue;
      double cx, cy, cw;
      if (!number(f[1], cx) || !number(f[2], cy) || !number(f[3], cw)) {
        now_[id] = home_[id];
        continue;
      }
      cx = cx / kSteps * width;
      cy = cy / kSteps * height;
      double w = std::max(smallest(), std::min(widest(), cw / kSteps * width));
      now_[id] = inside({cx - w / 2, cy - w * shape_ / 2, w, shape_});
    }
    if (meeting()) toHome();
  }

  // ---------------------------------------------------------------- moving

  int pick(double x, double y, int picked) const {
    for (int i = 0; i < count; i++) {
      int id = count == 1 ? kUpper : picked == kBoth ? 1 - i : i == 0 ? picked : 1 - picked;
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
    if (count == 2) other_ = goodOther_ = now_[1 - id];
    from_ = save();
    over_ = false;
    lines.clear();
  }

  bool isBad(int id) const { return over_ && moving_ == id; }

  bool isMirror() const { return mirror_; }

  void setMirror(bool on) {
    mirror_ = on && count == 2;
    if (!mirror_ || symmetrical()) return;
    std::string was = save();
    DsRect &a = now_[kUpper], &b = now_[kTouch];
    if (stacked(a, b)) {
      DsRect &high = a.y < b.y ? a : b;
      double w = std::min(a.w, b.w), bottom = high.bottom();
      high.y = bottom - w * shape_;
      a.w = b.w = w;
      a.x = b.x = (width - w) / 2;
    } else {
      bool left = a.x + a.w / 2 < b.x + b.w / 2;
      double w = std::min(width / 2, height / shape_);
      a.w = b.w = w;
      a.y = b.y = (height - w * shape_) / 2;
      (left ? a : b).x = width / 2 - w;
      (left ? b : a).x = width / 2;
    }
    remember(was);
  }

  void move(double dx, double dy) {
    lines.clear();
    DsRect r = start_;
    const DsRect o = other_, h = home_[moving_];
    const bool alone = count == 1, column = alone || stacked(start_, o);
    Stop sx, sy;
    if (sizing_) {
      bool centred = (mirror_ || alone) && column && std::fabs(r.x + r.w / 2 - width / 2) < unit;
      double max = std::min(centred ? width : width - r.x, (height - r.y) / shape_);
      if (mirror_ && !column && r.x < width / 2) max = std::min(max, width / 2 - r.x);
      r.w = std::max(start_.w + (centred ? 2 * dx : dx), (start_.h() + dy) / shape_);
      r.w = std::max(std::min(smallest(), max), std::min(max, r.w));
      if ((snap || guides) && alone) sx = nearest(r.w, max, {{h.w, r.x + h.w}, {max, r.x + max}});
      else if (snap || guides) sx = nearest(r.w, max, {{o.w, r.x + o.w}, {h.w, r.x + h.w}, {max, r.x + max}});
      if (snap && sx.found) r.w = sx.to;
      if (centred) {
        r.x = (width - r.w) / 2;
        sx.line = (width + sx.to) / 2;
      }
    } else {
      r.x += dx;
      r.y += dy;
      r = inside(r);
      if ((snap || guides) && alone) {
        sx = nearest(r.x, width - r.w, {{(width - r.w) / 2, width / 2}, {0, 0}, {width - r.w, width}, {h.x, h.x}});
        sy = nearest(r.y, height - r.h(),
                     {{0, 0}, {height - r.h(), height}, {h.y, h.y}, {camera_, camera_}, {(height - r.h()) / 2, height / 2}});
      } else if (snap || guides) {
        if (mirror_)
          sx = nearest(r.x, width - r.w,
                       {{(width - r.w) / 2, width / 2}, {0, 0}, {width - r.w, width}, {width / 2, width / 2},
                        {width / 2 - r.w, width / 2}, {h.x, h.x}});
        else
          sx = nearest(r.x, width - r.w,
                       {{(width - r.w) / 2, width / 2}, {0, 0}, {width - r.w, width}, {o.x, o.x}, {o.right() - r.w, o.right()},
                        {o.x + (o.w - r.w) / 2, o.x + o.w / 2}, {o.right(), o.right()}, {o.x - r.w, o.x}, {h.x, h.x},
                        {width - o.right(), width / 2}});
        if (mirror_ && !column)
          sy = nearest(r.y, height - r.h(), {{0, 0}, {height - r.h(), height}, {(height - r.h()) / 2, height / 2}, {h.y, h.y}});
        else
          sy = nearest(r.y, height - r.h(),
                       {{0, 0}, {height - r.h(), height}, {o.y, o.y}, {o.bottom() - r.h(), o.bottom()},
                        {o.y + (o.h() - r.h()) / 2, o.y + o.h() / 2}, {o.bottom(), o.bottom()}, {o.y - r.h(), o.y},
                        {h.y, h.y}, {camera_, camera_}, {(height - r.h()) / 2, height / 2},
                        {(o.y - r.h()) / 2, o.y / 2}, {(o.bottom() + height - r.h()) / 2, (o.bottom() + height) / 2}});
      }
      if (snap && sx.found) r.x = sx.to;
      if (snap && sy.found) r.y = sy.to;
    }
    if (guides && sx.found) lines.push_back({'v', sx.line, 0, 0, false});
    if (guides && sy.found) lines.push_back({'h', sy.line, 0, 0, false});
    now_[moving_] = r;
    if (mirror_) {
      if (guides) lines.push_back({'v', width / 2, 0, 0, true});
      now_[1 - moving_] = image(r);
    }
    over_ = !alone && meet(r, now_[1 - moving_]);
    if (!over_) {
      good_ = r;
      if (!alone) goodOther_ = now_[1 - moving_];
    }
  }

  bool end() {
    lines.clear();
    bool fine = !over_;
    if (over_) {
      now_[moving_] = good_;
      now_[1 - moving_] = goodOther_;
    }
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
    if (count == 1) id = kUpper;
    if (mirror_) id = kBoth;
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
      if (id == kBoth || id == k) now_[k] = inside({x + (now_[k].x - left) * f, y + (now_[k].y - top) * f, now_[k].w * f, shape_});
    if (id != kBoth && meeting()) now_[id] = beside(now_[id], now_[1 - id]);
    if (meeting()) {
      load(was);
      return kNoRoom;
    }
    remember(was);
    return kDone;
  }

  int main() const { return count == 2 && now_[kTouch].w > now_[kUpper].w ? kTouch : kUpper; }

  void flip() {
    if (count == 1) return;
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
    mirror_ = mirror_ && symmetrical();
  }

  void reset() {
    std::string was = save();
    toHome();
    mirror_ = mirror_ && symmetrical();
    remember(was);
  }

 private:
  struct Stop {
    double to = 0, line = 0;
    bool found = false;
  };
  static constexpr double kSteps = 100000;

  double camera_ = 0, shape_ = 0.75;
  DsRect home_[2], now_[2], start_, good_, other_, goodOther_;
  std::deque<std::string> undo_;
  int moving_ = kBoth;
  bool sizing_ = false, over_ = false, mirror_ = false;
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

  bool stacked(const DsRect &a, const DsRect &b) const {
    return std::min(a.bottom(), b.bottom()) - std::max(a.y, b.y) <= unit;
  }

  bool meeting() const { return count == 2 && meet(now_[kUpper], now_[kTouch]); }

  bool symmetrical() const {
    if (count == 1) return false;
    const DsRect &a = now_[kUpper], &b = now_[kTouch];
    return std::fabs(a.w - b.w) < 0.1 * unit && std::fabs(a.x + b.right() - width) < 0.1 * unit &&
           (stacked(a, b) || std::fabs(a.y - b.y) < 0.1 * unit);
  }

  DsRect image(const DsRect &r) const {
    DsRect m = {width - r.right(), r.y, r.w, shape_};
    if (stacked(start_, other_)) {
      if (other_.y < start_.y) m.y = other_.bottom() - m.h();
      else m.y = sizing_ ? r.bottom() + other_.y - start_.bottom() : other_.y;
    }
    return inside(m);
  }

  DsRect beside(const DsRect &r, const DsRect &o) const {
    const double ways[4][2] = {{o.right(), r.y}, {o.x - r.w, r.y}, {r.x, o.bottom()}, {r.x, o.y - r.h()}};
    DsRect best = r;
    double least = 1e300;
    for (const auto &at : ways) {
      double far = std::fabs(at[0] - r.x) + std::fabs(at[1] - r.y);
      if (far < least && at[0] > -0.001 && at[1] > -0.001 && at[0] + r.w < width + 0.001 && at[1] + r.h() < height + 0.001) {
        least = far;
        best = inside({at[0], at[1], r.w, shape_});
      }
    }
    return best;
  }

  void toHome() {
    for (int i = 0; i < count; i++) now_[i] = home_[i];
  }

  double widest() const { return std::min(width, height / shape_); }
  double smallest() const { return std::min(std::min(width, height) * 0.3, std::min(home_[kUpper].w, home_[count - 1].w)); }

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
