// swiftc ios/RetrodexVoidArchive.swift test/void/main.swift -o t && ./t <folder of make-game.mjs>
import CryptoKit
import Foundation

func ok(_ v: Bool, _ what: String) {
  if !v {
    print("FAILED: \(what)")
    exit(1)
  }
  print("ok: \(what)")
}

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let good = root.appendingPathComponent("good")
func there(_ path: String) -> Bool { FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path) }

var last: (Int64, Int64) = (0, 0)
ok(RetrodexVoidArchive.isThere(good), "found")
ok(try RetrodexVoidArchive.unpack(good) { last = ($0, $1) }, "opened")
ok(last.0 == last.1 && last.1 > 0, "progress reaches the end")
ok(!there("good/Game.rgssad") && !RetrodexVoidArchive.isThere(good), "the archive is gone")
for line in try String(contentsOf: root.appendingPathComponent("expected.txt"), encoding: .utf8).split(separator: "\n") {
  let name = String(line.dropFirst(65))
  let sha = SHA256.hash(data: try Data(contentsOf: good.appendingPathComponent(name))).map { String(format: "%02x", $0) }.joined()
  ok(sha == line.prefix(64), name)
}
ok(try FileManager.default.contentsOfDirectory(atPath: good.appendingPathComponent("Graphics/Characters").path).count == 2, "no second file for another letter case")
ok(try !RetrodexVoidArchive.unpack(good) { _, _ in }, "nothing to do the second time")
for (name, code) in [("no-key", "ERR_ARCHIVE_KEY"), ("no-exe", "ERR_ARCHIVE_KEY"), ("damaged", "ERR_ARCHIVE_DAMAGED"),
                     ("cut", "ERR_ARCHIVE_DAMAGED"), ("outside", "ERR_ARCHIVE_DAMAGED")] {
  do {
    _ = try RetrodexVoidArchive.unpack(root.appendingPathComponent(name)) { _, _ in }
    ok(false, "\(name) opened")
  } catch let e as RetrodexVoidArchive.Stop {
    ok(e.code == code && there("\(name)/Game.rgssad"), "\(name): \(e.message)")
  }
}
ok(!there("outside.txt"), "nothing outside the game")
