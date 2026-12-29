// The list of the cheats as the players of iPhone, Windows and Mac read it:
// the same file as in desktop/test/cheats.test.mjs and CheatsTest.java.
#include "../../../modules/retrodex-engine/ios/RetrodexCheats.h"
#include <cstdio>

static int failed = 0;
static void check(const char *what, bool ok) {
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  if (!ok) failed = 1;
}

int main() {
  using retrodex::Cheats;
  const std::string text = "retrodex-cheats 1 ok\n+ Money\n82025840 270F\n- Walk\n509197D3 542975F4\n78DA95DF 44018CB4\n";
  Cheats all = Cheats::parse(text);
  check("two cheats, one on", all.accepted && all.list.size() == 2 && all.on() == 1);
  check("the same text again", all.text() == text);
  std::string seen;
  auto apply = [&] {
    seen.clear();
    all.apply([&] { seen += "reset"; }, [&](unsigned i, bool on, const char *code) { seen += "|" + std::to_string(i) + (on ? "+" : "-") + code; });
  };
  apply();
  check("only the ones that are on", seen == "reset|0+82025840 270F");
  all.list[0].on = false;
  all.list[1].on = true;
  apply();
  check("lines in one code", seen == "reset|0+509197D3 542975F4+78DA95DF 44018CB4");
  check("turned over in the file", all.text().find("- Money\n") != std::string::npos && all.text().find("+ Walk\n") != std::string::npos);
  check("lines of Windows", Cheats::parse("retrodex-cheats 1\r\n+ A\r\n82025840 270F\r\n").text() == "retrodex-cheats 1\n+ A\n82025840 270F\n");
  check("nothing, or another file", Cheats::parse("").list.empty() && Cheats::parse("+ A\n82025840 270F\n").list.empty());
  return failed;
}
