// swiftc ios/RetrodexCloudSaves.swift test/cloud/main.swift -o t && ./t <games> <expected.txt> <empty folder>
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
ok(read(one.game.appendingPathComponent("Game.rxdata")) == nil, "game folder untouched")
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
ok(try FileManager.default.contentsOfDirectory(atPath: gba.backups.path).count == 5, "five backups")
print("\(checks) checks passed")
