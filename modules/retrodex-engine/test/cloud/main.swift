// swiftc ios/RetrodexCloudSaves.swift ios/RetrodexSaveFolders.swift ios/RetrodexVersionFacts.swift test/cloud/main.swift -o t && ./t <games> <expected.txt> <empty folder>
import Foundation

var checks = 0
func ok(_ v: Bool, _ what: String) {
  checks += 1
  if !v {
    print("FAILED: \(what)")
    exit(1)
  }
}
func url(_ p: String) -> URL { URL(fileURLWithPath: p) }
func write(_ f: URL, _ text: String, _ time: Double) throws {
  try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
  try Data(text.utf8).write(to: f)
  try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: time / 1000)], ofItemAtPath: f.path)
}
func read(_ f: URL) -> String? { (try? Data(contentsOf: f)).map { String(decoding: $0, as: UTF8.self) } }
func set(_ p: String...) -> [(name: String, data: Data)] {
  stride(from: 0, to: p.count, by: 2).map { (p[$0], Data(p[$0 + 1].utf8)) }
}

let args = CommandLine.arguments
for line in try String(contentsOf: url(args[2]), encoding: .utf8).split(separator: "\n") {
  let p = line.split(separator: " ").map(String.init)
  let fp = try RetrodexFingerprint.of(url(args[1]).appendingPathComponent(p[0]))
  ok(fp == p[1], "fingerprint of \(p[0]): \(fp)")
}

// The lines that may say a version: the same on every device.
let versioned = url(args[1]).appendingPathComponent("v")
var found = try RetrodexVersionFacts.code(versioned).map { "code \($0)" }
found += try RetrodexVersionFacts.texts(versioned).map { "text \($0)" }
found += try RetrodexVersionFacts.rom(url(args[1]).appendingPathComponent("v.gba")).map { "rom \($0)" }
let wanted = try String(contentsOf: url(args[2]).deletingLastPathComponent().appendingPathComponent("versions-expected.txt"), encoding: .utf8)
ok(found == wanted.split(separator: "\n").map(String.init), "versions: \(found)")

let root = url(args[3]), t = 1_700_000_000_000.0
func make(_ n: String, handheld: Bool = false) -> RetrodexCloudSaves {
  RetrodexCloudSaves(game: root.appendingPathComponent("games/\(n)"), saves: root.appendingPathComponent("saves/\(n)"),
                     backups: root.appendingPathComponent("backups/\(n)"), handheld: handheld, installedAt: t)
}

let one = make("One")
try write(one.game.appendingPathComponent("Data/Map001.rxdata"), "map", t + 900_000)
try write(one.game.appendingPathComponent("Shipped.rxdata"), "ships with the game", t)
ok(one.list().isEmpty, "no saves yet")
try write(one.saves.appendingPathComponent("Game.rxdata"), "v1", t + 100_000)
try write(one.saves.appendingPathComponent("Game_1.rxdata"), "slot 1", t + 100_000)
ok(one.list().map(\.name) == ["Game.rxdata", "Game_1.rxdata"], "two slots")
try one.replace(set("Game.rxdata", "v2"))
ok(one.list().map(\.name) == ["Game.rxdata"], "slots follow the chosen save")
ok(read(one.saves.appendingPathComponent("Game.rxdata")) == "v2", "replaced")
ok(read(one.game.appendingPathComponent("Game.rxdata")) == "v2", "also where an old game reads")
ok(read(one.game.appendingPathComponent("Shipped.rxdata")) == "ships with the game", "shipped file untouched")
let copy = one.backups.appendingPathComponent(try FileManager.default.contentsOfDirectory(atPath: one.backups.path)[0])
ok(read(copy.appendingPathComponent("Game.rxdata")) == "v1" && read(copy.appendingPathComponent("Game_1.rxdata")) == "slot 1", "backup")

let two = make("Two")
try write(two.saves.appendingPathComponent("Game.rxdata"), "imported once", t + 100_000)
try write(two.game.appendingPathComponent("Game.rxdata"), "played later", t + 200_000)
ok(read(two.list()[0].url) == "played later", "the last one written counts")
try two.replace(set("Game.rxdata", "from the cloud"))
ok(read(two.game.appendingPathComponent("Game.rxdata")) == "from the cloud", "written where the game reads")
ok(read(two.list()[0].url) == "from the cloud", "seen as the player's save")

let three = make("Three")
try FileManager.default.createDirectory(at: three.game, withIntermediateDirectories: true)
try three.replace(set("Game.rxdata", "x"))
ok(read(three.game.appendingPathComponent("Game.rxdata")) == "x" && read(three.saves.appendingPathComponent("Game.rxdata")) == "x", "both places")
for bad in ["../Game.rxdata", "a\\b.rxdata", "Game.exe", ".rxdata"] {
  ok((try? three.replace(set(bad, "evil"))) == nil, "accepted \(bad)")
}
ok((try? three.replace([])) == nil, "accepted nothing")

let gba = make("Gba", handheld: true)
try write(gba.saves.appendingPathComponent("game.sav"), "sram", t)
try write(gba.saves.appendingPathComponent("quick.state"), "state", t)
ok(gba.list().map(\.name) == ["game.sav"], "only the cartridge")
for i in 0..<8 {
  try gba.replace(set("game.sav", "sram\(i)"))
  usleep(3000)
}
ok(read(gba.saves.appendingPathComponent("quick.state")) == "state", "quick state untouched")
ok(gba.copies().count == 6, "six copies")

// Safety copies: only when something changed, the last of each day, back in use when asked.
let safe = make("Safe")
try FileManager.default.createDirectory(at: safe.game, withIntermediateDirectories: true)
try safe.snapshot()
ok(safe.copies().isEmpty, "nothing to copy")
try write(safe.saves.appendingPathComponent("Game.rxdata"), "good", t + 100_000)
try safe.snapshot()
try safe.snapshot()
ok(safe.copies().count == 1, "one copy of the same save")
ok(safe.files(of: safe.copies()[0])[0].mtime == t + 100_000, "the copy keeps its date")
try write(safe.saves.appendingPathComponent("Game.rxdata"), "damaged", t + 200_000)
try safe.restore(safe.copies()[0])
ok(read(safe.saves.appendingPathComponent("Game.rxdata")) == "good", "restored")
ok(read(safe.files(of: safe.copies()[0])[0].url) == "damaged", "what was there is a copy too")
for day in 1...12 {
  for n in 0..<2 {
    let id = Int64(t) + Int64(day) * 86_400_000 + Int64(n)
    try write(safe.backups.appendingPathComponent("\(id)/Game.rxdata"), "\(day).\(n)", t)
  }
}
try write(safe.saves.appendingPathComponent("Game.rxdata"), "today", t + 300_000)
try safe.snapshot()
ok(safe.copies().count == 10, "last six and seven days: \(safe.copies())")
try write(safe.backups.appendingPathComponent("part/Game.rxdata"), "half a copy", t)
ok(safe.copies().count == 10, "a copy left halfway does not count")
ok((try? safe.restore(1)) == nil, "restored a copy that is not there")

// A patch, or the game again, over a game that saves next to Game.ini.
let before = make("Patched")
try write(before.game.appendingPathComponent("Game.rxdata"), "forty hours", t + 100_000)
let beside = try before.protect()
try write(before.game.appendingPathComponent("Game.rxdata"), "ships with the patch", t + 500_000)
try RetrodexCloudSaves.giveBack(beside)
let after = RetrodexCloudSaves(game: before.game, saves: before.saves, backups: before.backups, handheld: false,
                               installedAt: Date().timeIntervalSince1970 * 1000)
ok(read(before.game.appendingPathComponent("Game.rxdata")) == "forty hours", "the game still finds the save")
ok(read(after.list()[0].url) == "forty hours", "still the player's save")

// A file of the game replaced by a save from the cloud is kept as well.
let hidden = make("Hidden")
try write(hidden.game.appendingPathComponent("Game.rxdata"), "looks old", t)
try hidden.replace(set("Game.rxdata", "cloud"))
ok(read(hidden.files(of: hidden.copies()[0])[0].url) == "looks old", "kept before replacing")

// Seen on 22/12/2026: a save only in the save folder, for a game that reads next to Game.ini.
func file(_ folder: URL, _ name: String) -> URL { folder.appendingPathComponent(name) }
let left = make("Left")
try FileManager.default.createDirectory(at: left.game, withIntermediateDirectories: true)
try write(file(left.saves, "Game.rxdata"), "left", t + 100_000)
try left.snapshot()
try left.restore(left.copies()[0])
ok(read(file(left.game, "Game.rxdata")) == "left", "restored where the game reads")
try left.replace(set("Game.rxdata", "cloud", "Game_1.rxdata", "slot"))
ok(read(file(left.game, "Game.rxdata")) == "cloud", "downloaded where the game reads")
try left.replace(set("Game.rxdata", "cloud"))
ok(left.list().count == 1 && read(file(left.game, "Game_1.rxdata")) == nil, "no slot comes back from the other place")
try left.add(set("Game_2.rxdata", "by hand"))
ok(left.list().count == 2 && read(file(left.game, "Game_2.rxdata")) == "by hand", "added next to the others")

// Both places have the player's save: a patch must not touch either.
let now = Date().timeIntervalSince1970 * 1000
let both = try left.protect()
try write(file(left.game, "Game.rxdata"), "ships with the patch", now)
left.installed(both)
try RetrodexCloudSaves.giveBack(both)
ok(read(file(left.game, "Game.rxdata")) == "cloud", "the game still finds it")
ok(left.list().count == 2, "still the player's")

// Left by a deleted game: a safety copy, then a clean start.
let again = make("Again")
try write(file(again.saves, "Game.rxdata"), "old playthrough", t)
try write(file(again.game, "Sample.rxdata"), "ships with the game", t + 900_000)
again.installed([])
try again.shelve()
ok(again.list().isEmpty && again.copies().count == 1, "shelved")
// Right after the import, or with the clock moved back: still the player's.
try write(file(again.game, "Game.rxdata"), "clock moved back", t - 86_400_000)
ok(again.list().count == 1, "seen with the clock moved back")
try write(file(again.saves, "Game.rxdata"), "written in the future", now + 86_400_000)
ok(read(again.list()[0].url) == "clock moved back", "a date in the future is not the newest")
try again.replace(set("Game.rxdata", "cloud"))
ok(again.copies().count == 3, "two files with the same name: both kept")

// Seen on 22/12/2026: put back today, played with the clock a day behind, then the clock put right.
let clock = make("Clock")
try FileManager.default.createDirectory(at: clock.game, withIntermediateDirectories: true)
func patch(_ s: RetrodexCloudSaves) throws {
  let kept = try s.protect()
  s.installed(kept)
  try RetrodexCloudSaves.giveBack(kept)
}
try write(file(clock.game, "Sample.rxdata"), "ships with the game", t)
try clock.replace(set("Game.rxdata", "put back"))
ok(clock.list().count == 1, "what ships with a game of an older Retrodex stays out")
try write(file(clock.game, "Game.rxdata"), "played after", now - 86_400_000)
ok(read(clock.list()[0].url) == "played after", "the file the game wrote, not the later date")
try patch(clock)
ok(read(clock.list()[0].url) == "played after", "still after a patch")
try write(file(clock.game, "Game.rxdata"), "played again", now - 172_800_000)
ok(read(clock.list()[0].url) == "played again", "and the one after")
// A game that saves in the save folder: the other copy is old, also after a patch.
try clock.replace(set("Game.rxdata", "put back"))
try write(file(clock.saves, "Game.rxdata"), "in the folder", now - 86_400_000)
try patch(clock)
ok(read(clock.list()[0].url) == "in the folder", "the old copy next to Game.ini does not win")

// Installed by an older Retrodex with the clock ahead.
let ahead = RetrodexCloudSaves(game: root.appendingPathComponent("games/Ahead"), saves: root.appendingPathComponent("saves/Ahead"),
                               backups: root.appendingPathComponent("backups/Ahead"), handheld: false, installedAt: now + 86_400_000)
try write(file(ahead.game, "Game.rxdata"), "played", now)
ok(ahead.list().count == 1, "seen even if the import looks like tomorrow")

// Games with the same folder name inside (SaveFolders): each has its own saves.
let files = root.appendingPathComponent("files"), gameRoot = files.appendingPathComponent("games")
func at(_ path: String) -> URL { files.appendingPathComponent(path) }
func installedGames() -> [URL] {
  ((try? FileManager.default.contentsOfDirectory(atPath: gameRoot.path)) ?? []).sorted().map { top in
    let dir = gameRoot.appendingPathComponent(top)
    let inside = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
    return inside.contains("Game.ini") ? dir : dir.appendingPathComponent(inside.first ?? "")
  }
}
func folders() -> RetrodexSaveFolders { RetrodexSaveFolders(root: files, gameRoot: gameRoot, installed: installedGames) }
func add(_ path: String) throws -> URL {
  try write(at("games/\(path)/Game.ini"), "[Game]", t)
  return at("games/\(path)")
}
let red = try add("Red/Game"), blue = try add("Blue/Game"), alone = try add("Alone")
try write(at("saves/Game/Game.rxdata"), "shared", t)
try write(at("saves/Game/retrodex-placed.txt"), "6 \(Int(t)) Game.rxdata", t)
try write(at("save-backups/Game/123/Game.rxdata"), "older", t - 1000)
try write(at("art/Game/hero-1.png"), "picture", t)
try write(at("saves/Alone/Game.rxdata"), "alone", t)
ok(try folders().of(alone) == "Alone", "a game with a name of its own keeps its folder")
ok(try folders().of(blue) == "Game" && folders().of(red) == "Game 2", "two games, two folders")
for n in ["Game", "Game 2"] {
  let saved = at("saves/\(n)/Game.rxdata")
  ok(read(saved) == "shared" && read(at("saves/\(n)/retrodex-placed.txt")) != nil, "\(n): nothing lost")
  let date = try FileManager.default.attributesOfItem(atPath: saved.path)[.modificationDate] as? Date
  ok(date.map { Int($0.timeIntervalSince1970) } == Int(t / 1000), "\(n): with its date")
  ok(read(at("save-backups/\(n)/123/Game.rxdata")) == "older" && read(at("art/\(n)/hero-1.png")) == "picture", "\(n): copies and pictures")
}
let green = try add("Green/Game")
ok(try folders().of(green) == "Game 3" && !FileManager.default.fileExists(atPath: at("saves/Game 3").path), "a new game starts with no saves of others")
_ = try add("Yellow/Game 4")
let pink = try add("Pink/Game")
ok(try folders().of(pink) == "Game 5", "never the name of another game")
// Deleted, with its saves: the same game finds its folder again.
try FileManager.default.removeItem(at: at("games/Red"))
try FileManager.default.removeItem(at: at("saves/Game 2"))
ok(try folders().of(add("Red/Game")) == "Game 2", "added again")
try FileManager.default.removeItem(at: at("games/Blue"))
ok(try folders().of(add("White/Game")) == "Game 6", "saves still there are never given away")
try FileManager.default.removeItem(at: at("saves/Game"))
ok(try folders().of(add("Black/Game")) == "Game 7" && read(at("save-backups/Game 7/123/Game.rxdata")) == "older",
   "safety copies of a deleted game: offered to a new one")
ok(try folders().of(add("Blue/Game")) == "Game" && read(at("save-backups/Game/123/Game.rxdata")) == "older", "and still there when it comes back")
try FileManager.default.removeItem(at: at("games/Blue"))
try FileManager.default.removeItem(at: at("save-backups/Game"))
ok(try folders().of(add("Violet/Game")) == "Game", "the name of a deleted game that left nothing is free")
ok(folders().isOwn(red) && !folders().isOwn(at("games/Never/Game")), "own")

// Not readable, or no space: nothing is guessed, nothing half done stays, and the next time goes on.
let half = root.appendingPathComponent("half"), halfGames = half.appendingPathComponent("games")
let a = halfGames.appendingPathComponent("A/Game"), b = halfGames.appendingPathComponent("B/Game")
for g in [a, b] { try write(g.appendingPathComponent("Game.ini"), "[Game]", t) }
try write(half.appendingPathComponent("saves/Game/Game.rxdata"), "shared", t)
let later = RetrodexSaveFolders(root: half, gameRoot: halfGames) { [a, b] }
let list = half.appendingPathComponent(RetrodexSaveFolders.listFile)
try write(list.appendingPathComponent("x"), "in the way", t)
ok((try? later.of(a)) == nil, "a list that cannot be read is never guessed")
try FileManager.default.removeItem(at: list)
let closed = half.appendingPathComponent("save-backups/Game")
try write(closed.appendingPathComponent("5/Game.rxdata"), "older", t)
try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: closed.path)
for _ in 0..<3 { ok(try later.of(a) == "Game" && later.of(b) == "Game" && !later.isOwn(a), "shared as before") }
try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: closed.path)
ok(try FileManager.default.contentsOfDirectory(atPath: half.appendingPathComponent("saves").path) == ["Game"], "nothing left behind")
ok(try later.of(b) == "Game 2" && later.of(a) == "Game", "goes on")
ok(read(half.appendingPathComponent("saves/Game 2/Game.rxdata")) == "shared", "complete")
print("\(checks) checks passed")
