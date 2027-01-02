// The dialogues of GBA and DS games read from memory (RetrodexWords.h), with
// memories made here: words that are written a few letters at a time.
#include "../../../modules/retrodex-engine/ios/RetrodexWords.h"
#include <cstdio>

using namespace retrodex;
static int failed = 0;
static void check(const char *what, bool ok) {
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  if (!ok) failed = 1;
}
static void put(uint8_t *at, uint32_t value, int bytes) {
  for (int i = 0; i < bytes; i++) at[i] = (uint8_t)(value >> (8 * i));
}
static string page(const Words &w) { return utf8(w.text.substr(w.from, w.to - w.from)); }

static vector<uint8_t> gba(const string &text) {
  vector<uint8_t> out;
  for (char c : text)
    out.push_back(c == ' ' ? 0 : c == '!' ? 0xAB : c == '.' ? 0xAD : c == '\n' ? 0xFB : c < 'a' ? 0xBB + c - 'A' : 0xD5 + c - 'a');
  out.push_back(0xFF);
  return out;
}

int main() {
  check("names are not shouted", utf8(quiet(u"PROF. BIRCH has a POK\u00c9MON.")) == "Prof. Birch has a Pok\u00e9mon.");
  check("initials stay", utf8(quiet(u"This gives EXP. and a TM.")) == "This gives EXP. and a TM.");
  check("a battle", begins(u"A wild Rattata appeared!") && begins(u"Foe Spearow used Growl!") && ends(u"Got away safely!") && !begins(u"I used to live here."));
  check("base64", base64("a\x1f" "b") == "YR9i" && base64("ab") == "YWI=" && base64("") == "");

  // Third generation: the words in the cartridge, a printer that goes over them.
  vector<uint8_t> rom(0x1000), state(0x61000 + 0x1000);
  const vector<uint8_t> words = gba("Welcome to my house!\nCome in and sit down.");
  std::copy(words.begin(), words.end(), rom.begin() + 0x200);
  rom[0x1FF] = 0xFF;
  GbaText reader(rom);
  uint8_t *printer = &state[0x21000 + 0x100];
  printer[0x1B] = 1;
  for (int i = 2; i < 18; i += 2) {
    put(printer, 0x08000200 + i, 4);
    reader.look(state.data(), state.size());
  }
  check("GBA: the page being written", page(reader) == "Welcome to my house!");
  check("GBA: what the app is told", reader.told() == base64("Welcome to my house! Come in and sit down.\x1f" "0\x1f" "20\x1f" "740\x1f" "1000\x1f\x1f" "0"));
  for (int i = 18; i < 30; i += 2) {
    put(printer, 0x08000200 + i, 4);
    reader.look(state.data(), state.size());
  }
  check("GBA: the next page", page(reader) == "Come in and sit down.");
  printer[0x1B] = 0;
  for (int i = 0; i < 30; i++) reader.look(state.data(), state.size());
  check("GBA: nothing when it is over", reader.told().empty());
  reader.look(state.data(), 100);
  check("GBA: a state too short", reader.text.empty());

  // A text written whole at once first, by a printer that is not in the table; then a dialogue seen late.
  GbaText late(rom);
  uint8_t *other = &state[0x21000 + 0x1000];
  other[0x1B] = 1;
  other[4] = 2;
  for (int i = 2; i < 30; i += 2) {
    put(other, 0x08000200 + i, 4);
    late.look(state.data(), state.size());
  }
  other[0x1B] = 0;
  for (int i = 0; i < 30; i++) late.look(state.data(), state.size());
  const vector<uint8_t> hello = gba("Well. Hello there and welcome to my house!");
  std::copy(hello.begin(), hello.end(), &state[0x21000 + 0x3000]);
  printer[0x1B] = 1;
  for (int i = 20; i < 32; i += 2) {
    put(printer, 0x02003000 + i, 4);
    late.look(state.data(), state.size());
  }
  check("GBA: another printer, seen late, from its first word", page(late) == "Well. Hello there and welcome to my house!");

  // Fourth generation.
  check("DS: which games", DsText::reads("IPKE") && DsText::reads("IREO") && !DsText::reads("ABCE") && !DsText::reads(""));
  vector<uint8_t> memory(0x400000);
  const string said = "Nice to meet you";
  for (size_t i = 0; i < said.size(); i++) put(&memory[0x1000 + 2 * i], said[i] == ' ' ? 0x1DE : said[i] < 'a' ? 0x12B + said[i] - 'A' : 0x145 + said[i] - 'a', 2);
  put(&memory[0x1000 + 2 * said.size()], 0xFFFF, 2);
  DsText ds("IPKE");
  for (int i = 1; i < 8; i++) {
    put(&memory[0x5000], 0x02001000 + 4 * i, 4);
    ds.look(memory.data(), memory.size());
  }
  check("DS: the words", page(ds) == said);
  vector<uint32_t> open(64 * 96, 0xF0F0F0), closed(64 * 96, 0x204020);
  for (int i = 0; i < 5; i++) {
    ds.look(memory.data(), memory.size());
    ds.seen(open.data());
  }
  check("DS: still there while its window is", page(ds) == said);
  ds.seen(closed.data());
  check("DS: gone with its window", ds.told().empty());
  return failed;
}
