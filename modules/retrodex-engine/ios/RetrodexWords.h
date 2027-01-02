// Reads the dialogues of GBA and DS Pokemon games from the console's memory,
// for the subtitles on the iPhone and on computers (engine/handheld): the same
// as GbaText.java and DsText.java, where the comments say how it is done.
// Nothing is written into the game.
#pragma once
#include <algorithm>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <map>
#include <set>
#include <string>
#include <vector>

namespace retrodex {
using std::string;
using std::u16string;
using std::vector;

inline bool upper(char16_t c) { return (c >= 'A' && c <= 'Z') || (c >= 0xC0 && c <= 0xDE && c != 0xD7) || c == 0x152; }
inline bool letter(char16_t c)
{
  return upper(c) || (c >= 'a' && c <= 'z') || (c >= 0xDF && c <= 0xFF && c != 0xF7) || (c >= 0x100 && c < 0x180) || c == 0xAA || c == 0xB5 || c == 0xBA;
}
inline char16_t lower(char16_t c) { return !upper(c) ? c : c == 0x152 ? 0x153 : c + 0x20; }
inline void calm(u16string &s, size_t from, size_t to)
{
  for (size_t i = from + 1; i < to; i++) s[i] = lower(s[i]);
}

/** POKéMON, PROF. BIRCH: the old games shout every name, the translator wants Pokémon, Prof. Birch. Same length. */
inline u16string quiet(u16string s)
{
  const size_t n = s.size();
  auto word = [&](size_t i) { return letter(s[i]) || (s[i] >= '0' && s[i] <= '9') || s[i] == '_'; };
  auto ascii = [&](size_t i) { return s[i] >= 'a' && s[i] <= 'z'; };
  bool mixed = false;
  for (size_t i = 0; i + 1 < n && !mixed; i++) mixed = (!i || !word(i - 1)) && ascii(i) && ascii(i + 1);
  if (!mixed) return s;
  auto stop = [&](size_t i) { return s[i] == '.' || s[i] == '!' || s[i] == '?' || s[i] == 0x2026; };
  auto loud = [&](size_t i) { return i < n && (upper(s[i]) || s[i] == '\'' || s[i] == ','); };
  // A sentence shouted whole is not made of names.
  for (size_t i = 0; i < n; i++) {
    if (!upper(s[i]) || !(i == 0 || (i > 1 && s[i - 1] == ' ' && stop(i - 2)))) continue;
    size_t e = i + 1, words = 1;
    while (loud(e)) e++;
    while (e < n && s[e] == ' ' && loud(e + 1)) {
      words++;
      for (e++; loud(e);) e++;
    }
    if (words < 3 || e >= n || !stop(e)) continue;
    calm(s, i, e);
    i = e - 1;
  }
  static const std::set<u16string> SHORT = { u"EXP", u"DNA", u"PKMN", u"EVS", u"IVS", u"III", u"VIII", u"VII", u"USA", u"GBA", u"HMS", u"TMS" };
  for (size_t i = 0; i < n; i++) {
    if (!upper(s[i]) || (i && letter(s[i - 1]))) continue;
    size_t e = i + 1;
    while (e < n && (upper(s[e]) || s[e] == 0xE9)) e++;
    if (e - i >= 3 && (e == n || !letter(s[e])) && !SHORT.count(s.substr(i, e - i))) calm(s, i, e);
    i = e - 1;
  }
  return s;
}

inline bool has(const u16string &s, const char16_t *what) { return s.find(what) != u16string::npos; }
inline bool opens(const u16string &s, const char16_t *what) { return s.compare(0, std::char_traits<char16_t>::length(what), what) == 0; }

/** Words that only a battle says, when it begins and when it ends. */
inline bool begins(const u16string &s)
{
  for (const char16_t *w : { u"A wild ", u"Wild ", u"The wild " })
    if (opens(s, w) && s.find(u" appeared", std::char_traits<char16_t>::length(w) + 1) != u16string::npos) return true;
  if (has(s, u"would like to battle") || has(s, u"challenge by") || has(s, u"challenged by") || has(s, u"sent out") || opens(s, u"Go! ")) return true;
  const size_t used = s.rfind(u"used ");
  return used != u16string::npos && s.back() == '!' && s.size() > used + 6 && s.find_first_of(u".!?", used + 5) == s.size() - 1;
}
inline bool ends(const u16string &s)
{
  return opens(s, u"Got away safely") || has(s, u"blacked out") || has(s, u"whited out") || has(s, u" got $") || has(s, u"was defeated") || opens(s, u"You defeated") || opens(s, u"Player defeated");
}

struct Page {
  u16string text;
  vector<int> at, starts { 0 };
};

inline string utf8(const u16string &s)
{
  string out;
  for (char16_t c : s) {
    if (c < 0x80) out += (char)c;
    else if (c < 0x800) { out += (char)(0xC0 | c >> 6); out += (char)(0x80 | (c & 63)); }
    else { out += (char)(0xE0 | c >> 12); out += (char)(0x80 | (c >> 6 & 63)); out += (char)(0x80 | (c & 63)); }
  }
  return out;
}

inline string base64(const string &in)
{
  static const char *T = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  string out;
  for (size_t i = 0; i < in.size(); i += 3) {
    uint32_t v = (uint8_t)in[i] << 16 | (i + 1 < in.size() ? (uint8_t)in[i + 1] << 8 : 0) | (i + 2 < in.size() ? (uint8_t)in[i + 2] : 0);
    out += T[v >> 18]; out += T[v >> 12 & 63];
    out += i + 1 < in.size() ? T[v >> 6 & 63] : '='; out += i + 2 < in.size() ? T[v & 63] : '=';
  }
  return out;
}

/** What is on the screen, for the translator. */
class Words
{
public:
  u16string text; // empty without a dialogue; the page is text[from, to)
  int from = 0, to = 0, top = 740, bottom = 1000;
  bool fight = false;
  virtual ~Words() {}

  /** The words as the preload of the RPG Maker games tells them, in base64; empty without. */
  string told() const
  {
    if (text.empty()) return "";
    auto n = [](int v) { return string("\x1f") + std::to_string(v); };
    return base64(utf8(text) + n(from) + n(to) + n(top) + n(bottom) + "\x1f\x1f" "0");
  }

protected:
  /** The page being written, "done" bytes of it; false when it is not a dialogue. */
  static bool cut(const Page &page, int done, int &a, int &b, u16string &shown)
  {
    const int here = (int)(std::lower_bound(page.at.begin(), page.at.end(), done) - page.at.begin());
    a = 0;
    b = (int)page.text.size();
    for (int q : page.starts) {
      // At the red arrow the pointer is on the next page, which is not written yet.
      if (q == 0 || q < here) a = q;
      else { b = q; break; }
    }
    // The space between two pages belongs to neither.
    while (b > a && page.text[b - 1] == ' ') b--;
    shown = page.text.substr(a, b - a);
    size_t i = 0;
    while (i < shown.size() && shown[i] <= ' ') i++;
    shown.erase(0, i);
    while (!shown.empty() && shown.back() <= ' ') shown.pop_back();
    for (size_t k = 1; k < shown.size(); k++)
      if (letter(shown[k]) && letter(shown[k - 1])) return true;
    return false;
  }
};

/** Third generation and its hacks, from a saved state of mGBA. */
class GbaText : public Words
{
  enum { VRAM = 0x1000, IWRAM = 0x19000, EWRAM = 0x21000, EWRAM_SIZE = 0x40000, STATE = 0x61000, PRINTER = 0x24 };
  typedef uint32_t Address;
  struct Box { int x, y, w, h, screen; };

  vector<uint8_t> mRom, mBefore;
  const uint8_t *s = nullptr;
  bool mRuby, mBoxed = false, mIdle = true;
  int mTable = -1, mTurn = 0, mQuiet = 0;
  std::map<int, int> mVotes;
  std::map<int, Address> mSeen, mStart;
  std::set<Address> mBuffers;

public:
  explicit GbaText(vector<uint8_t> rom) : mRom(std::move(rom))
  {
    // Ruby and Sapphire, the first two, write in a way of their own.
    mRuby = mRom.size() > 0xB0 && mRom[0xAC] == 'A' && mRom[0xAD] == 'X' && (mRom[0xAE] == 'V' || mRom[0xAE] == 'P');
  }

  /** The names of the creatures, from the list every game has. */
  vector<u16string> names()
  {
    vector<u16string> out;
    for (bool loud : { true, false }) {
      const vector<uint8_t> a = code(loud ? "BULBASAUR" : "Bulbasaur"), b = code(loud ? "IVYSAUR" : "Ivysaur");
      for (size_t i = 0; i + 30 < mRom.size(); i++) {
        if (mRom[i] != a[0] || !is(a, i)) continue;
        for (size_t step = 11; step < 600; step += step < 20 ? 1 : 4) {
          if (!is(b, i + step)) continue;
          size_t at = i;
          for (int k = 0; k < 1500 && at + step < mRom.size(); k++, at += step) {
            Page p;
            if (!read(0x08000000 + (Address)at, p) || p.text.size() >= step) break;
            if (p.text.size() > 2 && upper(p.text[0])) { calm(p.text, 0, p.text.size()); out.push_back(p.text); }
          }
          return out;
        }
      }
    }
    return out;
  }

  /** One look, some ten times a second. */
  void look(const uint8_t *state, size_t size)
  {
    if (!state || size < STATE) return;
    s = state;
    if (!mRuby && mTurn++ % (mIdle ? 2 : 30) == 0) find();
    Box box;
    const bool boxed = mRuby ? rubyBox(box) : findBox(box);
    const bool printing = mRuby ? ruby(boxed) : mTable >= 0 && printers(boxed);
    mIdle = !printing;
    if (printing) {
      mQuiet = 0;
      mBoxed = boxed;
    } else if (!text.empty()) {
      mQuiet++;
      // All written: it stays as long as its window; where no window is seen, for a while.
      mBoxed |= boxed;
      if (mBoxed ? !boxed && mQuiet > (fight ? 15 : 1) : mQuiet > 25) text.clear();
    }
    if (boxed) {
      top = std::max(0, (box.y - 1) * 50);
      bottom = std::min(1000, (box.y + box.h + 1) * 50);
      fight = !mRuby && box.screen < 28;
    }
    if (mRuby) mBefore.assign(s, s + STATE);
  }

private:
  bool is(const vector<uint8_t> &a, size_t at) const { return at + a.size() <= mRom.size() && !memcmp(&mRom[at], a.data(), a.size()); }
  static vector<uint8_t> code(const char *word)
  {
    vector<uint8_t> out;
    for (; *word; word++) out.push_back(*word < 'a' ? 0xBB + *word - 'A' : 0xD5 + *word - 'a');
    out.push_back(0xFF);
    return out;
  }
  int u16(int at) const { return s[at] | s[at + 1] << 8; }
  Address u32(int at) const { return (Address)u16(at) | (Address)u16(at + 2) << 16; }

  /** One byte of the console's memory, -1 outside. */
  int at(Address address) const
  {
    const Address page = address >> 24, low = address & 0xFFFFFF;
    if (page == 2) return low < EWRAM_SIZE ? s[EWRAM + low] : -1;
    return page >= 8 && page < 10 && address - 0x08000000 < mRom.size() ? mRom[address - 0x08000000] : -1;
  }

  bool printer(int p) const
  {
    if (s[p + 0x1B] != 1) return false;
    const int page = s[p + 3];
    const Address call = u32(p + 0x10);
    return (page == 2 || page == 8 || page == 9) && s[p + 4] < 32 && s[p + 5] < 13 && s[p + 0x1C] < 9 && s[p + 0x1D] < 33 && (call == 0 || call >> 25 == 4);
  }

  void find()
  {
    int moving = -1;
    for (int p = EWRAM; p < EWRAM + EWRAM_SIZE - PRINTER; p += 4) {
      if (!printer(p)) continue;
      const Address words = u32(p);
      const int table = p - s[p + 4] * PRINTER;
      Page page;
      if (!read(words, page) || page.text.size() < 2 || table < EWRAM) continue;
      const auto old = mSeen.find(p);
      const Address before = old == mSeen.end() ? 0 : old->second;
      mSeen[p] = words;
      // A few letters on: the copy the game prepares before each text jumps instead.
      if (before && words > before && words - before < 60 && !ended(before, words)) {
        mVotes[table]++;
        if (!mStart.count(p)) mStart[p] = start(before);
        moving = table;
      }
    }
    // A text written whole at once passes through a printer of its own, which
    // is not in the table: when ours does nothing, the one at work is right.
    if (mIdle && moving >= 0) {
      mTable = moving;
      return;
    }
    int best = 0;
    for (const auto &v : mVotes)
      if (v.second > best) { best = v.second; mTable = v.first; }
  }

  bool printers(bool boxed)
  {
    bool any = false;
    for (int w = 0; w < 32; w++) {
      const int p = mTable + w * PRINTER;
      if (p + PRINTER > EWRAM + EWRAM_SIZE) break;
      if (!printer(p) || s[p + 4] != w) continue;
      const Address now = u32(p);
      const auto known = mStart.find(p);
      Address first = known == mStart.end() ? 0 : known->second;
      if (!first || now < first || now - first > 1500 || ended(first, now)) mStart[p] = first = start(now);
      Page page;
      if (any || !read(first, page)) continue;
      any = show(page, (int)(now - first), boxed);
    }
    return any;
  }

  bool show(const Page &page, int done, bool boxed)
  {
    int a, b;
    u16string shown;
    // A list, a number, one word of a menu: not a dialogue.
    if (!cut(page, done, a, b, shown) || (!boxed && shown.find(u' ') == u16string::npos)) return false;
    if (mRuby) fight = begins(shown) || (fight && !ends(shown) && !boxed);
    text = page.text;
    from = a;
    to = b;
    return true;
  }

  bool ruby(bool boxed)
  {
    if (mBefore.size() != STATE) return false;
    const uint8_t *was = mBefore.data();
    int best = -1, most = 0;
    for (int p = IWRAM; p < EWRAM + EWRAM_SIZE - 4; p += 4) {
      const int page = s[p + 3];
      if ((page != 2 && page != 8) || (p < EWRAM && p >= IWRAM + 0x8000)) continue;
      const int now = u16(p - 2), old = was[p - 2] | was[p - 1] << 8;
      if (now <= old || now - old > 90 || now > 1200 || memcmp(s + p, was + p, 3)) continue;
      const Address words = u32(p);
      Page text;
      if (!read(words, text) || text.text.size() < 4 || ended(words, words + now - 1)) continue;
      if (now > most) { most = now; best = p; }
    }
    Page page;
    return best >= 0 && read(u32(best), page) && show(page, most, boxed);
  }

  bool ended(Address a, Address b) const
  {
    for (Address i = a; i < b; i++)
      if (at(i) == 0xFF) return true;
    return false;
  }

  /** Back over the words to the end of the text before, or to the empty memory before a buffer; "now" when there is none. */
  Address back(Address now) const
  {
    for (Address i = 1; i <= 600; i++) {
      const int c = at(now - i), before = at(now - i - 1);
      if (c == 0xFF || (c == 0 && before == 0 && now >> 24 == 2)) return now - i + 1;
      // Not a letter: only after the sign of a colour, a pause or a name.
      if (c < 0 || (letters().of[c].empty() && c < 0xFA && before != 0xFC && before != 0xFD && at(now - i - 2) != 0xFC)) break;
    }
    return now;
  }

  /** First seen some letters late: back to where the words begin. */
  Address start(Address now)
  {
    Address first = back(now);
    if (first == now) {
      Address close = 0;
      for (Address b : mBuffers)
        if (b <= now && now - b <= 16) close = std::max(close, b);
      if (close) return close;
      auto one = [](int c) { return (c >= 0xBB && c <= 0xEE) || c == 0x1B; };
      while (now - first < 12 && one(at(first - 1))) first--;
    }
    if (first >> 24 == 2) mBuffers.insert(first);
    return first;
  }

  struct Letters {
    u16string of[256];
    uint8_t more[32] = {};
    Letters()
    {
      of[0] = u" ";
      for (int i = 0; i < 10; i++) of[0xA1 + i] = u16string(1, '0' + i);
      for (int i = 0; i < 26; i++) { of[0xBB + i] = u16string(1, 'A' + i); of[0xD5 + i] = u16string(1, 'a' + i); }
      static const uint8_t codes[] = { 0x1B, 0xAB, 0xAC, 0xAD, 0xAE, 0xB0, 0xB1, 0xB2, 0xB3, 0xB4, 0xB5, 0xB6, 0xB7, 0xB8, 0xB9, 0xBA, 0xF0, 0x2D, 0x2E, 0x5B, 0x5C, 0x5D, 0x35, 0x36, 0x53, 0x54 };
      static const char16_t *signs[] = { u"\u00e9", u"!", u"?", u".", u"-", u"\u2026", u"\u201c", u"\u201d", u"\u2018", u"'", u"\u2642", u"\u2640", u"$", u",", u"\u00d7", u"/", u":", u"&", u"+", u"%", u"(", u")", u"=", u";", u"PK", u"MN" };
      for (size_t i = 0; i < sizeof codes; i++) of[codes[i]] = signs[i];
      // The European games: the accents, in the same places in all of them.
      static const uint8_t accented[] = { 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x19, 0x1A, 0x1C, 0x1D, 0x1E, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2A, 0x2B, 0x51, 0x52, 0x5A, 0x68, 0x6F };
      static const u16string accents = u"\u00c0\u00c1\u00c2\u00c7\u00c8\u00c9\u00ca\u00cb\u00cc\u00ce\u00cf\u00d2\u00d3\u00d4\u0152\u00d9\u00da\u00db\u00d1\u00df\u00e0\u00e1\u00e7\u00e8\u00ea\u00eb\u00ec\u00ee\u00ef\u00f2\u00f3\u00f4\u0153\u00f9\u00fa\u00fb\u00f1\u00ba\u00aa\u00bf\u00a1\u00cd\u00e2\u00ed";
      for (size_t i = 0; i < sizeof accented; i++) of[accented[i]] = accents.substr(i, 1);
      // Colours, pauses, sounds: how many bytes follow each code.
      static const uint8_t m[][2] = { { 1, 1 }, { 2, 1 }, { 3, 1 }, { 4, 3 }, { 5, 1 }, { 6, 1 }, { 8, 1 }, { 11, 2 }, { 12, 1 }, { 13, 1 }, { 14, 1 }, { 16, 2 }, { 17, 1 }, { 18, 1 }, { 19, 1 }, { 20, 1 } };
      for (const auto &x : m) more[x[0]] = x[1];
    }
  };

  static const Letters &letters() { static const Letters all; return all; }

  /** The words at an address, up to their end; false when they are not words. */
  bool read(Address address, Page &page) const
  {
    const Letters &L = letters();
    u16string out;
    for (int i = 0; i < 1200; i++) {
      const int c = at(address + i);
      if (c < 0) return false;
      if (c == 0xFF) { page.text = quiet(out); return true; }
      if (c == 0xFC) { const int code = at(address + i + 1); i += 1 + (code >= 0 && code < 32 ? L.more[code] : 0); continue; }
      if (c == 0xFD) { i++; continue; }
      const u16string &one = c == 0xFE || c == 0xFA || c == 0xFB ? L.of[0] : L.of[c];
      if (one.empty()) return false;
      page.at.insert(page.at.end(), one.size(), i);
      out += one;
      if (c == 0xFB) page.starts.push_back((int)out.size());
    }
    return false;
  }

  /** The window of the dialogue, in tiles. */
  bool findBox(Box &best) const
  {
    bool any = false;
    for (int screen = 0; screen < 32; screen++) {
      const int base = VRAM + screen * 0x800;
      auto tile = [&](int x, int y) { return u16(base + (y * 32 + x) * 2); };
      for (int y = 0; y < 20; y++)
        for (int x = 0; x < 5; x++) {
          const int first = tile(x, y);
          if (x > 0 && first == tile(x - 1, y) + 1) continue;
          int w = 1, h = 1;
          while (x + w < 30 && tile(x + w, y) == first + w) w++;
          if (w < 20) continue;
          while (y + h < 20 && tile(x, y + h) == first + w * h && tile(x + w - 1, y + h) == first + w * h + w - 1) h++;
          // The lowest of the wide and short ones.
          if (h >= 3 && h <= 6 && (!any || y > best.y)) { best = { x, y, w, h, screen }; any = true; }
        }
    }
    return any;
  }

  /** Ruby and Sapphire: the sides of the frame, the same four rows one under the other. */
  bool rubyBox(Box &box) const
  {
    for (int screen = 0; screen < 32; screen++) {
      const int base = VRAM + screen * 0x800;
      auto tile = [&](int x, int y) { return u16(base + (y * 32 + x) * 2); };
      for (int y = 16; y >= 0; y--)
        for (int x = 0; x < 5; x++) {
          const int left = tile(x, y);
          if (!left) continue;
          for (int w = 20; x + w < 30; w++) {
            int h = 0;
            while (h < 4 && tile(x, y + h) == left && tile(x + w, y + h) == left + 2) h++;
            if (h == 4) { box = { x + 1, y, w - 1, 4, screen }; return true; }
          }
        }
    }
    return false;
  }
};

/** Fourth and fifth generation and their hacks, upper screen, from the console's memory. */
class DsText : public Words
{
  enum { SIZE = 0x400000 };
  bool mFifth, mFirst = true;
  vector<uint8_t> mNow, mOld;
  const uint8_t *s = nullptr;
  std::map<int, int> mStart;
  int mPointer = -1, mBegin = 0, mQuiet = 0;
  vector<uint32_t> mWindow;

public:
  /** The picture given to seen(): both screens, one over the other. */
  enum { WIDE = 64, HIGH = 96 };

  /** From the game's code in the header: games that write in some other way are not read. */
  static bool reads(const string &code) { return fourth(code) || fifth(code); }
  explicit DsText(const string &code) : mFifth(fifth(code)), mNow(SIZE), mOld(SIZE) {}

  void look(const uint8_t *memory, size_t size)
  {
    if (!memory || size < SIZE) return;
    mNow.swap(mOld);
    memcpy(mNow.data(), memory, SIZE);
    s = mNow.data();
    mQuiet++;
    if (!mFirst) walk();
    mFirst = false;
  }

  /** A small picture of both screens (WIDE x HIGH, 0xRRGGBB): asked only while there is a dialogue. */
  void seen(const uint32_t *picture)
  {
    if (text.empty()) return;
    // The frame of the window and its empty sides: the same as long as it is open.
    if (mWindow.empty() && mQuiet >= 2) {
      // The fifth generation also speaks in a window at the top.
      const bool up = light(picture, 2) >= 14 && light(picture, 38) < 10;
      top = up ? 0 : 740;
      bottom = up ? 260 : 1000;
    }
    const int first = top == 0 ? 1 : 38;
    vector<uint32_t> now;
    for (int y = first; y < first + 9; y += 4)
      for (int x : { 2, 3, 4, 52, 54, 56, 58, 60, 61 }) now.push_back(picture[y * WIDE + x]);
    for (int x = 6; x < 60; x += 6) now.push_back(picture[(first + 9) * WIDE + x]);
    if (mWindow.empty()) {
      // Some looks later, when it has finished opening.
      if (mQuiet >= 2) mWindow = now;
      return;
    }
    size_t other = 0;
    for (size_t i = 0; i < now.size(); i++) other += distance(now[i], mWindow[i]) > 90;
    if (other > now.size() * 0.45) {
      text.clear();
      mPointer = -1;
      mWindow.clear();
    }
  }

private:
  static bool one(const string &code, const char *list) { return code.size() >= 3 && strstr(list, code.substr(0, 3).c_str()); }
  static bool fourth(const string &code) { return one(code, "ADA APA CPU IPK IPG"); }
  static bool fifth(const string &code) { return one(code, "IRB IRA IRE IRD"); }
  int u16(int at) const { return s[at] | s[at + 1] << 8; }
  static int value(const uint8_t *p) { return p[0] | p[1] << 8 | (p[2] & 0x3F) << 16; }

  void walk()
  {
    int best = -1, most = -1;
    for (int i = 0; i < SIZE; i += 4) {
      // 0x02000000-0x023FFFFF, even.
      if (s[i + 3] != 2 || (s[i + 2] & 0xC0) || (s[i] & 1) || mOld[i + 3] != 2) continue;
      const int now = value(s + i), was = mOld[i] | mOld[i + 1] << 8 | mOld[i + 2] << 16;
      if (now == was || now - was > 48 || now - was < 2 || was < 4 || now > SIZE - 64 || !words(was, now)) continue;
      // Of more than one, that with the longest words: the dialogue.
      const int first = start(i, was), longest = length(first);
      if (longest > most) { most = longest; best = i; mBegin = first; }
    }
    // At the red arrow, or all written: the same words until the window closes.
    if (best < 0 && (mPointer < 0 || text.empty())) return;
    if (best >= 0) mPointer = best;
    show(mBegin, value(s + mPointer));
  }

  void show(int first, int now)
  {
    Page page;
    int a, b;
    u16string shown;
    if (now < first || now - first > 4000 || !read(first, page) || !cut(page, now - first, a, b, shown) || shown.find(u' ') == u16string::npos) return;
    if (page.text != text || a != from) {
      mQuiet = 0;
      mWindow.clear();
      if (begins(shown)) fight = true;
      else if (ends(shown)) fight = false;
    }
    text = page.text;
    from = a;
    to = b;
  }

  static int light(const uint32_t *picture, int first)
  {
    int n = 0;
    for (int y = first; y < first + 8; y += 3)
      for (int x = 6; x < 60; x += 9) {
        const uint32_t c = picture[y * WIDE + x];
        n += std::min(c >> 16 & 255, std::min(c >> 8 & 255, c & 255)) > 200;
      }
    return n;
  }
  static int distance(uint32_t a, uint32_t b)
  {
    int sum = 0;
    for (int k = 0; k < 24; k += 8) sum += std::abs((int)(a >> k & 255) - (int)(b >> k & 255));
    return sum;
  }

  bool good(int c) const
  {
    return mFifth ? (c >= 0x20 && c < 0x180) || c == 0xFFFE || c == 0xF000 || (c >= 0x2010 && c < 0x2030) || (c >= 0x246D && c < 0x2490)
      : (c >= 0x121 && c < 0x1F0) || c == 0xE000 || c == 0x25BC || c == 0x25BD || c == 0xFFFE;
  }
  /** What may stand in a control code: its kind, how many numbers, the numbers. */
  static bool code(int c) { return c < 0x20 || (c >= 0xBD00 && c < 0xC000) || (c >= 0xFF00 && c < 0xFF10) || (c >= 0x200 && c < 0x210); }

  bool words(int a, int b) const
  {
    int letters = 0;
    for (int i = a; i < b; i += 2) {
      const int c = u16(i);
      if (good(c)) letters++;
      else if (!code(c)) return false;
    }
    return letters > 0 && (good(u16(b)) || u16(b) == 0xFFFF || code(u16(b)));
  }

  int start(int pointer, int was)
  {
    const auto known = mStart.find(pointer);
    Page page;
    if (known != mStart.end() && known->second <= was && was - known->second < 4000 && read(known->second, page) && !ended(known->second, was)) return known->second;
    int a = was;
    while (a > 2 && was - a < 2400 && (good(u16(a - 2)) || (a > 8 && code(u16(a - 2)) && (good(u16(a - 4)) || code(u16(a - 4))) && inCode(a - 2)))) a -= 2;
    if (mStart.size() > 200) mStart.clear();
    return mStart[pointer] = a;
  }

  /** One of the numbers after the mark of a control code. */
  bool inCode(int at) const
  {
    for (int i = 1; i <= 4; i++)
      if (at >= 2 * i && u16(at - 2 * i) == (mFifth ? 0xF000 : 0xFFFE)) return true;
    return false;
  }
  bool ended(int a, int b) const
  {
    for (int i = a; i < b; i += 2)
      if (u16(i) == 0xFFFF) return true;
    return false;
  }
  int length(int first) const
  {
    int n = 0;
    while (n < 1200 && first + 2 * n < SIZE - 2 && u16(first + 2 * n) != 0xFFFF) n++;
    return n;
  }

  u16string sign(int c) const
  {
    static const u16string SIGNS = u"!?,.\u2026\u00b7/\u2018'\u201c\u201d\u201e\u00ab\u00bb()\u2642\u2640+-*#=&~:;";
    if (c == (mFifth ? 0x246D : -1)) return u"\u2642";
    if (mFifth) return c == 0x246E ? u"\u2640" : c == 0x2486 ? u"PK" : c == 0x2487 ? u"MN" : c == 0x2019 ? u"'" : c >= 0x246D && c < 0x2490 ? u"" : u16string(1, (char16_t)c);
    if (c < 0x12B) return u16string(1, '0' + c - 0x121);
    if (c < 0x145) return u16string(1, 'A' + c - 0x12B);
    if (c < 0x15F) return u16string(1, 'a' + c - 0x145);
    if (c < 0x19F) return u16string(1, 0xC0 + c - 0x15F);
    if (c >= 0x1AB && c < 0x1AB + (int)SIGNS.size()) return SIGNS.substr(c - 0x1AB, 1);
    return c == 0x1D2 ? u"%" : c == 0x1DE ? u" " : c == 0x1E0 ? u"PK" : c == 0x1E1 ? u"MN" : c == 0x1A8 ? u"$" : u"";
  }

  bool read(int first, Page &page) const
  {
    u16string out;
    for (int i = 0; i < 1600 && first + 2 * i < SIZE - 8; i++) {
      const int c = u16(first + 2 * i);
      if (c == 0xFFFF) { page.text = quiet(out); return true; }
      u16string add;
      bool fresh = false;
      if (c == (mFifth ? 0xF000 : 0xFFFE)) {
        const int kind = u16(first + 2 * i + 2), more = u16(first + 2 * i + 4);
        if (more > 8) return false;
        i += 2 + more;
        fresh = mFifth && kind == 0xBE01;
        if (mFifth && kind == 0xBE00) add = u" ";
      } else if (!mFifth && (c == 0x25BC || c == 0x25BD)) {
        fresh = c == 0x25BC;
        add = u" ";
      } else if (c == (mFifth ? 0xFFFE : 0xE000)) add = u" ";
      else if (!good(c)) return false;
      else add = sign(c);
      if (add == u" " && !out.empty() && out.back() == ' ') add.clear();
      page.at.insert(page.at.end(), add.size(), 2 * i);
      out += add;
      if (fresh) page.starts.push_back((int)out.size());
    }
    return false;
  }
};
} // namespace retrodex
