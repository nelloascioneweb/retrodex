import Foundation

/// RPG Maker lets a game rename its program: with Uranium.exe the engine reads
/// Uranium.ini and Uranium.rgssad instead of Game.ini and Game.rgssad. Here
/// these games get the usual names, so the engine, the saves and the online
/// service find them like any other. X.ini stays too: the preload reads the
/// game's own name from it. Same rules as GameNames.kt and desktop/src/names.ts.
enum RetrodexNames {
  static let archives = ["rgssad", "rgss2a", "rgss3a"]
  static let scripts = ["data/scripts.rxdata", "data/scripts.rvdata", "data/scripts.rvdata2"]

  /// Folder ("" or "a/b/", in lower case) and name of a game with other names
  /// in this list of files, the closest to the top: X.ini next to X.rgssad, or
  /// to X.exe and Data/Scripts.
  static func find(_ names: [String]) -> (dir: String, name: String)? {
    let all = Set(names.map { $0.lowercased() })
    var best: (dir: String, name: String)?
    for n in all where n.hasSuffix(".ini") {
      let slash = n.lastIndex(of: "/")
      let dir = slash.map { String(n[...$0]) } ?? ""
      let name = String(n.dropFirst(dir.count).dropLast(4))
      if name.isEmpty || name == "game" { continue }
      let isGame = archives.contains { all.contains("\(dir)\(name).\($0)") }
        || (all.contains("\(dir)\(name).exe") && scripts.contains { all.contains(dir + $0) })
      if !isGame { continue }
      if let b = best, (b.dir.count, b.dir, b.name) < (dir.count, dir, name) { continue }
      best = (dir, name)
    }
    return best
  }

  /// Gives the usual names to a game that has others. Also after a patch or a
  /// new copy, which bring the game's own names again. True if [dir] has a
  /// Game.ini in the end.
  @discardableResult
  static func adopt(_ dir: URL) -> Bool {
    let fm = FileManager.default
    let ini = dir.appendingPathComponent("Game.ini")
    let hasIni = fm.fileExists(atPath: ini.path)
    guard let top = try? fm.contentsOfDirectory(atPath: dir.path) else { return hasIni }
    func named(_ name: String) -> String? { top.first { $0.lowercased() == name.lowercased() } }
    // With a Game.exe the other program is not the game.
    if hasIni && named("Game.exe") != nil { return true }
    let data = named("Data").flatMap { try? fm.contentsOfDirectory(atPath: dir.appendingPathComponent($0).path) } ?? []
    guard let other = find(top + data.map { "data/" + $0 }), other.dir.isEmpty,
          let own = named(other.name + ".ini"),
          let raw = try? Data(contentsOf: dir.appendingPathComponent(own)),
          let text = String(data: raw, encoding: .isoLatin1),
          text.range(of: "(?im)^\\s*Scripts\\s*=", options: .regularExpression) != nil else { return hasIni }
    do {
      for ext in archives {
        guard let archive = named("\(other.name).\(ext)") else { continue }
        if let old = named("Game." + ext) { try fm.removeItem(at: dir.appendingPathComponent(old)) }
        try fm.moveItem(at: dir.appendingPathComponent(archive), to: dir.appendingPathComponent("Game." + ext))
      }
      // mkxp.json can hold the program's name for the engine.
      if let json = named("mkxp.json").map({ dir.appendingPathComponent($0) }),
         let bytes = try? Data(contentsOf: json), let config = String(data: bytes, encoding: .isoLatin1) {
        let pattern = "(?i)(\"execName\"\\s*:\\s*\")" + NSRegularExpression.escapedPattern(for: other.name) + "\""
        let fixed = config.replacingOccurrences(of: pattern, with: "$1Game\"", options: .regularExpression)
        if fixed != config { try fixed.data(using: .isoLatin1)?.write(to: json) }
      }
      // Last: a folder with Game.ini is a finished game.
      try raw.write(to: ini)
      return true
    } catch {
      return hasIni
    }
  }
}
