import Foundation

/// The name of the folder that each game has inside saves/, save-backups/ and
/// art/: the one of the game's own folder, unless another game has it already.
/// Many games come in a folder called just "Game", and two of them must never
/// share their saves. Who has which name is written in save-folders.txt.
///
/// Until 0.2.21 such games did share: the first time each gets a copy of all
/// there is, so none loses anything. Same rules in SaveFolders.java.
struct RetrodexSaveFolders {
  /// Holds saves/ and the others.
  let root: URL
  /// The installed games, one folder each.
  let gameRoot: URL
  /// Finds the folders with the games themselves.
  let installed: () -> [URL]

  /// One line for each game: its id, a tab, the name of its folder.
  static let listFile = "save-folders.txt"
  private static let kinds = ["saves", "save-backups", "art"]
  private static let lock = NSRecursiveLock()

  /// The folder name of [game].
  func of(_ game: URL) throws -> String {
    Self.lock.lock()
    defer { Self.lock.unlock() }
    // Not readable: guessing could give a game the saves of another.
    if let known = try read()[id(game)] { return known }
    do {
      if let name = try settle(game)[id(game)] { return name }
      throw cloudError("No save folder for \(game.path)")
    } catch {
      // No space left: as before, unless the name is taken.
      let name = game.lastPathComponent
      if try !taken(name, read(), byId(game)) { return name }
      throw error
    }
  }

  /// Whether the folder of [game] is certainly of no other game.
  func isOwn(_ game: URL) -> Bool {
    Self.lock.lock()
    defer { Self.lock.unlock() }
    return (try? read())?[id(game)] != nil
  }

  /// Gives a folder to every installed game that has none yet. Call before adding a game.
  @discardableResult
  func settle(_ game: URL? = nil) throws -> [String: String] {
    Self.lock.lock()
    defer { Self.lock.unlock() }
    var names = try read()
    let games = byId(game)
    // Games with the same name and no folder yet have shared theirs so far.
    var waiting: [String: [String]] = [:]
    for id in games.keys.sorted() where names[id] == nil { waiting[games[id]!.lastPathComponent, default: []].append(id) }
    for name in waiting.keys.sorted() {
      let ids = waiting[name]!
      let isTaken = taken(name, names, games)
      // The one that keeps the folder comes last: if this stops half way, the next time goes on.
      for i in ids.indices.reversed() {
        var to = name
        if isTaken || i > 0 {
          to = free(name, names, games)
          if !isTaken {
            try copyAll(name, to: to)
          } else if !inUse(name, names, games) {
            // Only the safety copies of a deleted game are there: maybe the new one is another version of it.
            try copy(folder("save-backups", name), to: folder("save-backups", to))
          }
        } else {
          // Of a deleted game that left nothing.
          names = names.filter { $0.value != name }
        }
        names[ids[i]] = to
        try write(names)
      }
    }
    return names
  }

  private func folder(_ kind: String, _ name: String) -> URL {
    root.appendingPathComponent(kind, isDirectory: true).appendingPathComponent(name, isDirectory: true)
  }

  private func byId(_ game: URL?) -> [String: URL] {
    var games: [String: URL] = [:]
    for g in installed() + (game.map { [$0] } ?? []) { games[id(g)] = g }
    return games
  }

  /// By a game, or by the safety copies that a deleted one left and finds again when it comes back.
  private func taken(_ name: String, _ names: [String: String], _ games: [String: URL]) -> Bool {
    inUse(name, names, games) || (names.values.contains(name) && exists("save-backups", name))
  }

  /// A deleted game takes its saves with it.
  private func inUse(_ name: String, _ names: [String: String], _ games: [String: URL]) -> Bool {
    names.contains { id, folder in folder == name && (games[id] != nil || exists("saves", name)) }
  }

  private func exists(_ kind: String, _ name: String) -> Bool {
    FileManager.default.fileExists(atPath: folder(kind, name).path)
  }

  /// All that the games shared, or nothing: what is left half way would fill the storage at every new try.
  private func copyAll(_ name: String, to: String) throws {
    do {
      try copy(folder("saves", name), to: folder("saves", to))
      try copy(folder("save-backups", name), to: folder("save-backups", to))
    } catch {
      try? FileManager.default.removeItem(at: folder("saves", to))
      try? FileManager.default.removeItem(at: folder("save-backups", to))
      throw error
    }
    // Only pictures: the app finds them again.
    try? copy(folder("art", name), to: folder("art", to))
  }

  private func free(_ name: String, _ names: [String: String], _ games: [String: URL]) -> String {
    var n = 2
    while true {
      let next = "\(name) \(n)"
      if !names.values.contains(next), !games.values.contains(where: { $0.lastPathComponent == next }),
         !Self.kinds.contains(where: { exists($0, next) }) { return next }
      n += 1
    }
  }

  /// What tells a game from the others: its folder among the installed ones.
  /// Not the whole path, which changes with every update of the app.
  private func id(_ game: URL) -> String {
    let base = gameRoot.resolvingSymlinksInPath().standardizedFileURL.pathComponents
    let at = game.resolvingSymlinksInPath().standardizedFileURL.pathComponents
    return at.count > base.count && Array(at.prefix(base.count)) == base ? at[base.count] : at.joined(separator: "/")
  }

  private func read() throws -> [String: String] {
    let file = root.appendingPathComponent(Self.listFile)
    guard FileManager.default.fileExists(atPath: file.path) else { return [:] }
    var names: [String: String] = [:]
    for line in String(decoding: try Data(contentsOf: file), as: UTF8.self).components(separatedBy: "\n") {
      let parts = line.components(separatedBy: "\t")
      if parts.count == 2, !parts[0].isEmpty { names[Self.plain(parts[0])] = Self.plain(parts[1]) }
    }
    return names
  }

  private func write(_ names: [String: String]) throws {
    let text = names.keys.sorted().map { Self.safe($0) + "\t" + Self.safe(names[$0]!) + "\n" }.joined()
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try Data(text.utf8).write(to: root.appendingPathComponent(Self.listFile), options: .atomic)
  }

  private static func safe(_ s: String) -> String {
    s.replacingOccurrences(of: "%", with: "%25").replacingOccurrences(of: "\t", with: "%09").replacingOccurrences(of: "\n", with: "%0A")
  }

  private static func plain(_ s: String) -> String {
    s.replacingOccurrences(of: "%0A", with: "\n").replacingOccurrences(of: "%09", with: "\t").replacingOccurrences(of: "%25", with: "%")
  }

  /// Complete or not there at all, with the dates of the files: they tell which save is in use.
  private func copy(_ from: URL, to: URL) throws {
    let fm = FileManager.default
    guard fm.fileExists(atPath: from.path) else { return }
    let part = to.appendingPathExtension("part")
    try? fm.removeItem(at: part)
    do {
      try fm.copyItem(at: from, to: part)
      try fm.moveItem(at: part, to: to)
    } catch {
      try? fm.removeItem(at: part)
      throw error
    }
  }
}
