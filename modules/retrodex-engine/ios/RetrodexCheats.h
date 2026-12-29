/**
 * The cheats of a GBA, GB or DS game, on iPhone, Windows and Mac: "cheats.txt"
 * in the game's folder, written by the app (src/lib/cheats/core.ts has the
 * format). Here they are only read, turned on and off, and given to the
 * emulator. Android has the same rules in Cheats.java.
 */
#pragma once

#include <algorithm>
#include <string>
#include <vector>

namespace retrodex {

struct Cheat {
  std::string name, code;
  bool on = false;
};

struct Cheats {
  /** The player has read the warning, and has a copy of the save of before. */
  bool accepted = false;
  std::vector<Cheat> list;

  static const char *head() { return "retrodex-cheats 1"; }

  static Cheats parse(const std::string &text)
  {
    Cheats all;
    bool first = true;
    for (size_t at = 0; at < text.size();) {
      const size_t end = std::min(text.find('\n', at), text.size());
      std::string line = text.substr(at, end - at);
      at = end + 1;
      if (!line.empty() && line.back() == '\r') line.pop_back();
      if (first) {
        if (line.rfind(head(), 0) != 0) return all;
        all.accepted = line == std::string(head()) + " ok";
        first = false;
      } else if (line.size() > 1 && (line[0] == '+' || line[0] == '-') && line[1] == ' ') {
        Cheat cheat;
        cheat.name = line.substr(2);
        cheat.on = line[0] == '+';
        all.list.push_back(cheat);
      } else if (!line.empty() && !all.list.empty()) {
        std::string &code = all.list.back().code;
        if (!code.empty()) code += '\n';
        code += line;
      }
    }
    return all;
  }

  std::string text() const
  {
    std::string out = head();
    out += accepted ? " ok\n" : "\n";
    for (const Cheat &c : list) out += (c.on ? "+ " : "- ") + c.name + "\n" + c.code + "\n";
    return out;
  }

  int on() const
  {
    return (int)std::count_if(list.begin(), list.end(), [](const Cheat &c) { return c.on; });
  }

  /** On the emulator's thread: takes away the cheats of before and gives the ones that are on. */
  template <class Reset, class Set>
  void apply(Reset reset, Set set) const
  {
    reset();
    unsigned index = 0;
    for (const Cheat &c : list) {
      if (!c.on) continue;
      std::string code = c.code;
      std::replace(code.begin(), code.end(), '\n', '+');
      set(index++, true, code.c_str());
    }
  }
};

} // namespace retrodex
