// Runs the commands of a script on RetrodexPadLayout.h and prints what it
// answers, in the same words as PadTest.java (see run.sh).
#include "../../ios/RetrodexPadLayout.h"
#include <fstream>
#include <iostream>
using namespace retrodex;

static Ids list(const std::string &s) {
  Ids out;
  std::stringstream in(s);
  for (std::string f; std::getline(in, f, ',');) out.push_back(f);
  return out;
}
static std::string join(const Ids &l) {
  std::string s;
  for (size_t i = 0; i < l.size(); i++) s += (i ? "," : "") + l[i];
  return s;
}
static std::string orNull(const std::string &s) { return s.empty() ? "null" : s; }

int main(int, char **argv) {
  std::ifstream in(argv[1]);
  PadLayout p;
  for (std::string line; std::getline(in, line);) {
    std::stringstream words(line);
    std::vector<std::string> a;
    for (std::string w; words >> w;) a.push_back(w);
    if (a.empty()) continue;
    auto d = [&](int i) { return atof(a[i].c_str()); };
    std::string out;
    Ids ids = a.size() > 1 ? list(a[1]) : Ids{};
    const Ids *some = a.size() > 1 && a[1] == "*" ? nullptr : &ids;
    if (a[0] == "screen") { p = PadLayout(d(1), d(2), d(3)); continue; }
    else if (a[0] == "key") { p.add(a[1], d(2), d(3), d(4), d(5), a[6] == "1"); continue; }
    else if (a[0] == "menu") { p.setMenu(d(1), d(2), d(3), d(4)); continue; }
    else if (a[0] == "set") {
      bool on = a[2] == "1";
      (a[1] == "guides" ? p.guides : a[1] == "snap" ? p.snap : a[1] == "mirror" ? p.mirror : p.group) = on;
    }
    else if (a[0] == "load") p.load(a.size() > 1 ? a[1] : "");
    else if (a[0] == "begin") out = join(p.begin(a[1]));
    else if (a[0] == "move") {
      PadBox b = p.startBox();
      p.move(b.x() + d(1) * p.unit, b.y() + d(2) * p.unit);
      for (const PadLine &l : p.lines) {
        char t[128];
        snprintf(t, sizeof t, "%c %.1f %.1f %.1f %d,", l.type, l.a, l.b, l.c, l.dashed);
        out += t;
      }
    }
    else if (a[0] == "end") out = orNull(p.end());
    else if (a[0] == "resize") out = orNull(p.resize(some, atoi(a[2].c_str())));
    else if (a[0] == "undo") p.undo();
    else if (a[0] == "reset") out = p.reset(some) ? "true" : "false";
    else if (a[0] == "pick") out = orNull(p.pick(d(1), d(2)));
    else continue;
    for (const PadKey &k : p.keys)
      if (k.x - k.w / 2 < -0.01 || k.x + k.w / 2 > p.width + 0.01 || k.y - k.h / 2 < -0.01 || k.y + k.h / 2 > p.height + 0.01)
        out += " OUTSIDE:" + k.id;
    std::cout << line << " -> " << out << " [" << p.save() << "] " << join(p.clashes()) << "\n";
  }
}
