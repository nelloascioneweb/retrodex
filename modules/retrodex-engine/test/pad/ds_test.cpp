// Runs the commands of a script on RetrodexDsScreens.h and prints what it
// answers, in the same words as DsTest.java (see run.sh).
#include "../../ios/RetrodexDsScreens.h"
#include <fstream>
#include <iostream>
using namespace retrodex;

// printf rounds a half its own way in each language.
static long long tenths(double v) { return (long long)std::floor(v * 10 + 0.5); }

int main(int, char **argv) {
  std::ifstream in(argv[1]);
  DsScreens p;
  for (std::string line; std::getline(in, line);) {
    std::stringstream words(line);
    std::vector<std::string> a;
    for (std::string w; words >> w;) a.push_back(w);
    if (a.empty()) continue;
    auto d = [&](int i) { return atof(a[i].c_str()); };
    auto n = [&](int i) { return atoi(a[i].c_str()); };
    std::string out;
    char t[256];
    if (a[0] == "screen") { p = DsScreens(d(1), d(2), d(3), d(4)); continue; }
    else if (a[0] == "upright") { p = DsScreens::upright(d(1), d(2), d(3), d(4)); continue; }
    else if (a[0] == "home") { p.setHome(n(1), d(2), d(3), d(4)); continue; }
    else if (a[0] == "set") (a[1] == "guides" ? p.guides : p.snap) = a[2] == "1";
    else if (a[0] == "load") p.load(a.size() > 1 ? a[1] : "");
    else if (a[0] == "pick") out = std::to_string(p.pick(d(1), d(2), n(3)));
    else if (a[0] == "begin") p.begin(n(1), a[2] == "1");
    else if (a[0] == "move") {
      p.move(d(1) * p.unit, d(2) * p.unit);
      for (const PadLine &l : p.lines) {
        snprintf(t, sizeof t, "%c %lld,", l.type, tenths(l.a));
        out += t;
      }
      if (p.isBad(0)) out += "bad0";
      if (p.isBad(1)) out += "bad1";
    }
    else if (a[0] == "end") out = p.end() ? "1" : "0";
    else if (a[0] == "resize") out = std::to_string(p.resize(n(1), n(2)));
    else if (a[0] == "mirror") p.setMirror(a[1] == "1");
    else if (a[0] == "flip") p.flip();
    else if (a[0] == "undo") p.undo();
    else if (a[0] == "reset") p.reset();
    else continue;
    for (int k = 0; k < p.count; k++) {
      const DsRect &r = p.get(k);
      if (r.x < -0.01 || r.y < -0.01 || r.right() > p.width + 0.01 || r.bottom() > p.height + 0.01) out += " OUTSIDE:" + std::to_string(k);
    }
    const DsRect &u = p.get(0), b = p.count == 2 ? p.get(1) : DsRect{0, 0, 0};
    if (p.count == 2 && a[0] != "move" && std::min(u.right(), b.right()) - std::max(u.x, b.x) > 1.01 * p.unit &&
        std::min(u.bottom(), b.bottom()) - std::max(u.y, b.y) > 1.01 * p.unit)
      out += " OVER";
    snprintf(t, sizeof t, "%lld,%lld,%lld %lld,%lld,%lld %d %d %d", tenths(u.x), tenths(u.y), tenths(u.w), tenths(b.x), tenths(b.y), tenths(b.w), p.percent(0), p.count == 2 ? p.percent(1) : 0, p.canUndo());
    std::cout << line << " -> " << out << " [" << p.save() << "] " << t << (p.isMirror() ? " mirror" : "") << "\n";
  }
}
