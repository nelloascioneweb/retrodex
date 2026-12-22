import Compression
import CryptoKit
import Foundation

// Cloud saves on iPhone: the same rules as the Android CloudSaves.java and
// GameFingerprint.java. Foundation only, so that a small test program can use
// it too (test/cloud/main.swift).

func cloudError(_ text: String) -> NSError {
  NSError(domain: "RetrodexCloudSaves", code: 1, userInfo: [NSLocalizedDescriptionKey: text])
}

func cloudHex(_ digest: some Sequence<UInt8>) -> String {
  digest.map { String(format: "%02x", $0) }.joined()
}

/// The player's saves as the cloud sees them (src/cloud): list them, and put
/// others in their place without ever losing the old ones.
struct RetrodexCloudSaves {
  let game: URL
  let saves: URL
  let backups: URL
  let handheld: Bool
  /// When the game or its patch was imported (ms), 0 if unknown.
  let installedAt: Double

  /// Files modified less than this long after the import are the game's own.
  static let importMargin: Double = 60_000
  /// Safety copies kept for each game: the last ones, and the last one of each recent day.
  static let keepLast = 6, keepDays = 7
  /// Folders of a game that never hold saves: some have thousands of files.
  static let skip: Set<String> = ["data", "graphics", "audio", "fonts", "scripts", "plugins"]

  static func isSaveName(_ name: String) -> Bool {
    let n = name.lowercased()
    return n.hasSuffix(".rxdata") || n.hasSuffix(".rvdata") || n.hasSuffix(".rvdata2")
  }

  struct Item {
    let name: String
    let url: URL
    let size: Int
    let mtime: Double
  }

  /// The current saves. With two files of the same name the last one written counts.
  func list() -> [Item] {
    var found: [String: Item] = [:]
    if handheld {
      if let i = item(saves.appendingPathComponent("game.sav")) { found[i.name] = i }
    } else {
      collect(saves, &found, after: 0, depth: 0)
      collect(game, &found, after: installedAt > 0 ? installedAt + Self.importMargin : 0, depth: 0)
    }
    return found.values.sorted { $0.name < $1.name }
  }

  private func item(_ url: URL) -> Item? {
    guard let a = try? FileManager.default.attributesOfItem(atPath: url.path),
          a[.type] as? FileAttributeType == .typeRegular,
          let size = (a[.size] as? NSNumber)?.intValue, size > 0 else { return nil }
    let time = ((a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0) * 1000
    return Item(name: url.lastPathComponent, url: url, size: size, mtime: time.rounded())
  }

  private func collect(_ dir: URL, _ out: inout [String: Item], after: Double, depth: Int) {
    guard depth <= 4, let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return }
    for name in names.sorted() {
      let url = dir.appendingPathComponent(name)
      var isDir: ObjCBool = false
      guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
      if isDir.boolValue {
        if !Self.skip.contains(name.lowercased()) { collect(url, &out, after: after, depth: depth + 1) }
      } else if Self.isSaveName(name), let i = item(url), i.mtime > after {
        if out[name] == nil || i.mtime > out[name]!.mtime { out[name] = i }
      }
    }
  }

  static func sha256(_ data: Data) -> String { cloudHex(SHA256.hash(data: data)) }

  /// Puts [files] in place of the current saves. The old ones are first copied
  /// to [backups]; if anything goes wrong they stay in use.
  func replace(_ files: [(name: String, data: Data)]) throws {
    let fm = FileManager.default
    if files.isEmpty { throw cloudError("No saves to write") }
    for f in files {
      if f.name.contains("/") || f.name.contains("\\") || f.name.hasPrefix(".") { throw cloudError("Bad name \(f.name)") }
      if !(handheld ? f.name == "game.sav" : Self.isSaveName(f.name)) { throw cloudError("Not a save: \(f.name)") }
    }
    let old = list()
    try fm.createDirectory(at: saves, withIntermediateDirectories: true)

    // 1. A copy of what is there now, and of the game's own files about to be replaced.
    var kept = old
    if !handheld {
      for f in files where !old.contains(where: { $0.name == f.name }) {
        if let beside = item(game.appendingPathComponent(f.name)) { kept.append(beside) }
      }
    }
    try keep(kept)

    // 2. The new files, complete, next to where they go.
    let saveRoot = saves.standardizedFileURL.path + "/"
    // Never saved here: nobody knows yet where the game reads, so both places get the files.
    let inGame = !handheld && (old.isEmpty || old.contains {
      !$0.url.standardizedFileURL.path.hasPrefix(saveRoot) || fm.fileExists(atPath: game.appendingPathComponent($0.name).path)
    })
    var moves: [(part: URL, target: URL)] = []
    let now = Date()
    for f in files {
      var targets = [saves.appendingPathComponent(f.name)]
      let beside = game.appendingPathComponent(f.name)
      if let was = old.first(where: { $0.name == f.name })?.url, !was.standardizedFileURL.path.hasPrefix(saveRoot) {
        targets.append(was)
      } else if inGame || (!handheld && fm.fileExists(atPath: beside.path)) {
        targets.append(beside)
      }
      for t in targets {
        let part = t.appendingPathExtension("cloudpart")
        moves.append((part, t))
        do {
          try Self.write(f.data, to: part)
        } catch {
          for m in moves { try? fm.removeItem(at: m.part) }
          throw error
        }
      }
    }

    // 3. Renames only: each one happens completely or not at all.
    for m in moves {
      guard rename(m.part.path, m.target.path) == 0 else { throw cloudError("Cannot replace \(m.target.lastPathComponent)") }
      try? fm.setAttributes([.modificationDate: now], ofItemAtPath: m.target.path)
    }

    // 4. Slots that the other save does not have (their copy is in step 1).
    let names = Set(files.map(\.name))
    for i in list() where !names.contains(i.name) { try? fm.removeItem(at: i.url) }

    // 5. Where the player had left the game before: it belongs to the old save.
    if handheld { try? fm.removeItem(at: saves.appendingPathComponent("resume.state")) }
  }

  // MARK: safety copies

  /// A copy of the current saves, unless the last copy is the same. Made
  /// before every game starts and before anything touches the saves: it needs
  /// no account and is what "Safety copies" in the game's menu shows.
  func snapshot() throws { try keep(list()) }

  /// The safety copies, newest first.
  func copies() -> [Int64] {
    ((try? FileManager.default.contentsOfDirectory(atPath: backups.path)) ?? []).compactMap { Int64($0) }.sorted(by: >)
  }

  func files(of copy: Int64) -> [Item] {
    let dir = backups.appendingPathComponent(String(copy))
    return ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
      .compactMap { item(dir.appendingPathComponent($0)) }
  }

  /// Puts a safety copy back in use; the saves of now become a copy too.
  func restore(_ copy: Int64) throws {
    guard copies().contains(copy) else { throw cloudError("No copy \(copy)") }
    try replace(try files(of: copy).map { ($0.name, try Data(contentsOf: $0.url)) })
  }

  private func keep(_ now: [Item]) throws {
    if now.isEmpty { return }
    let fm = FileManager.default
    let all = copies()
    if let last = all.first, try same(files(of: last), now) { return }
    // Complete or not there at all: it gets its name only at the end.
    let part = backups.appendingPathComponent("part", isDirectory: true)
    try? fm.removeItem(at: part)
    try fm.createDirectory(at: part, withIntermediateDirectories: true)
    do {
      for i in now {
        let to = part.appendingPathComponent(i.name)
        try Self.write(try Data(contentsOf: i.url), to: to)
        try? fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: i.mtime / 1000)], ofItemAtPath: to.path)
      }
    } catch {
      try? fm.removeItem(at: part)
      throw error
    }
    // Always after the others, even if the clock went back.
    let id = max(Int64(Date().timeIntervalSince1970 * 1000), (all.first ?? 0) + 1)
    try fm.moveItem(at: part, to: backups.appendingPathComponent(String(id)))

    var days = Set<Int64>()
    for (n, copy) in copies().enumerated() {
      let lastOfDay = days.insert(copy / 86_400_000).inserted && days.count <= Self.keepDays
      if n >= Self.keepLast && !lastOfDay { try? fm.removeItem(at: backups.appendingPathComponent(String(copy))) }
    }
  }

  private func same(_ a: [Item], _ b: [Item]) throws -> Bool {
    guard a.count == b.count else { return false }
    for i in a {
      guard let other = b.first(where: { $0.name == i.name }), other.size == i.size,
            try Data(contentsOf: i.url) == Data(contentsOf: other.url) else { return false }
    }
    return true
  }

  /// Returns only once the file is on the storage.
  private static func write(_ data: Data, to url: URL) throws {
    try data.write(to: url)
    let h = try FileHandle(forWritingTo: url)
    defer { try? h.close() }
    try h.synchronize()
  }

  // MARK: files put over an installed game

  /// Call before a patch, or the game itself, is extracted over an installed
  /// game: a save next to Game.ini could be overwritten by one that ships
  /// with it, and would look older than the installation. Give the result to
  /// [giveBack] afterwards.
  func protect() throws -> [(url: URL, data: Data)] {
    try snapshot()
    if handheld { return [] }
    let saveRoot = saves.standardizedFileURL.path + "/"
    var beside: [(url: URL, data: Data)] = []
    for i in list() where !i.url.standardizedFileURL.path.hasPrefix(saveRoot) {
      let data = try Data(contentsOf: i.url)
      beside.append((i.url, data))
      // The save folder has no date limit: there it stays the player's.
      try FileManager.default.createDirectory(at: saves, withIntermediateDirectories: true)
      let to = saves.appendingPathComponent(i.name)
      try data.write(to: to, options: .atomic)
      try? FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: i.mtime / 1000)], ofItemAtPath: to.path)
    }
    return beside
  }

  static func giveBack(_ beside: [(url: URL, data: Data)]) throws {
    for (url, data) in beside {
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try data.write(to: url, options: .atomic)
    }
  }
}

/// Tells two versions of an RPG Maker game apart from the game's own code.
/// The rules are explained in GameFingerprint.java and must give the same text.
enum RetrodexFingerprint {
  static let mb = 1024 * 1024

  static func of(_ game: URL) throws -> String {
    var sha = SHA256()
    if let scripts = scriptsFile(game) {
      let raw = [UInt8](try Data(contentsOf: scripts))
      if let codes = codes(raw) {
        for code in codes {
          withUnsafeBytes(of: UInt32(code.count).bigEndian) { sha.update(bufferPointer: $0) }
          sha.update(data: code)
        }
      } else {
        sha.update(data: raw)
      }
    } else {
      for name in ["Game.rgssad", "Game.rgss2a", "Game.rgss3a"] {
        if let archive = child(game, name) {
          try ends(archive, &sha)
          break
        }
      }
    }
    if let folder = child(game, "Scripts") {
      var files: [(String, URL)] = []
      rubyFiles(folder, "", &files, 0)
      // Byte order, as in the other two versions (not the language's order).
      for (name, url) in files.sorted(by: { $0.0.utf8.lexicographicallyPrecedes($1.0.utf8) }) {
        sha.update(data: Data(name.utf8))
        sha.update(data: try Data(contentsOf: url))
      }
    }
    return String(cloudHex(sha.finalize()).prefix(32))
  }

  /// Whatever changes when the code changes: lets the caller keep the result.
  static func stamp(_ game: URL) -> String {
    func time(_ u: URL?) -> String {
      guard let u, let a = try? FileManager.default.attributesOfItem(atPath: u.path) else { return "-" }
      return "\(a[.size] ?? 0):\((a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
    }
    return [scriptsFile(game), child(game, "Scripts"), game.appendingPathComponent("retrodex.json")].map(time).joined(separator: "|")
  }

  /// A file or folder of [dir] whatever its letter case; [path] may have subfolders.
  static func child(_ dir: URL, _ path: String) -> URL? {
    let fm = FileManager.default
    var at = dir
    for part in path.split(separator: "/").map(String.init) {
      guard let names = try? fm.contentsOfDirectory(atPath: at.path),
            let hit = names.first(where: { $0 == part }) ?? names.first(where: { $0.lowercased() == part.lowercased() })
      else { return nil }
      at = at.appendingPathComponent(hit)
    }
    return at
  }

  private static func scriptsFile(_ game: URL) -> URL? {
    var tries: [String] = []
    if let ini = child(game, "Game.ini"), let data = try? Data(contentsOf: ini),
       let text = String(data: data, encoding: .isoLatin1) {
      for line in text.components(separatedBy: CharacterSet(charactersIn: "\r\n")) {
        let p = line.split(separator: "=", maxSplits: 1)
        if p.count == 2, p[0].trimmingCharacters(in: .whitespaces).lowercased() == "scripts" {
          tries.append(p[1].trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\\", with: "/"))
        }
      }
    }
    tries += ["Data/Scripts.rxdata", "Data/Scripts.rvdata", "Data/Scripts.rvdata2"]
    for t in tries where !t.isEmpty && !t.contains("..") && !t.hasPrefix("/") && !t.contains(":") {
      var isDir: ObjCBool = false
      if let f = child(game, t), FileManager.default.fileExists(atPath: f.path, isDirectory: &isDir), !isDir.boolValue { return f }
    }
    return nil
  }

  private static func rubyFiles(_ dir: URL, _ prefix: String, _ out: inout [(String, URL)], _ depth: Int) {
    guard depth <= 6, let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return }
    for n in names {
      let url = dir.appendingPathComponent(n), name = prefix + n.lowercased()
      var isDir: ObjCBool = false
      guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
      if isDir.boolValue { rubyFiles(url, name + "/", &out, depth + 1) } else if name.hasSuffix(".rb") { out.append((name, url)) }
    }
  }

  private static func ends(_ file: URL, _ sha: inout SHA256) throws {
    let h = try FileHandle(forReadingFrom: file)
    defer { try? h.close() }
    let size = try h.seekToEnd()
    withUnsafeBytes(of: size.bigEndian) { sha.update(bufferPointer: $0) }
    try h.seek(toOffset: 0)
    sha.update(data: try h.read(upToCount: mb) ?? Data())
    if size > UInt64(mb) {
      try h.seek(toOffset: size - UInt64(mb))
      sha.update(data: try h.read(upToCount: mb) ?? Data())
    }
  }

  // MARK: the scripts file: a Ruby Marshal array of [number, name, zlib text]

  private struct Bad: Error {}

  /// The code of each script, or nil when the file is something else.
  static func codes(_ raw: [UInt8]) -> [[UInt8]]? {
    var m = Marshal(b: raw)
    do {
      guard try m.next() == 4, try m.next() == 8, try m.next() == UInt8(ascii: "[") else { return nil }
      let count = try m.integer()
      guard count >= 0 else { return nil }
      var out: [[UInt8]] = []
      for _ in 0..<count {
        guard try m.next() == UInt8(ascii: "["), try m.integer() == 3 else { return nil }
        try m.skipSmall()
        try m.skipSmall()
        guard let code = inflate(try m.string()) else { return nil }
        out.append(code)
      }
      return m.at == raw.count ? out : nil
    } catch {
      return nil
    }
  }

  private static func inflate(_ x: ArraySlice<UInt8>) -> [UInt8]? {
    // Compression reads raw deflate: the 2 bytes of the zlib header are skipped.
    guard x.count > 6, x.first == 0x78 else { return nil }
    let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
    defer { stream.deallocate() }
    guard compression_stream_init(stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else { return nil }
    defer { compression_stream_destroy(stream) }
    var buffer = [UInt8](repeating: 0, count: 64 * 1024)
    var out: [UInt8] = []
    return x.dropFirst(2).withUnsafeBufferPointer { src -> [UInt8]? in
      stream.pointee.src_ptr = src.baseAddress!
      stream.pointee.src_size = src.count
      while true {
        let (status, n): (compression_status, Int) = buffer.withUnsafeMutableBufferPointer { b in
          stream.pointee.dst_ptr = b.baseAddress!
          stream.pointee.dst_size = b.count
          let s = compression_stream_process(stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
          return (s, b.count - stream.pointee.dst_size)
        }
        out.append(contentsOf: buffer[0..<n])
        if status == COMPRESSION_STATUS_END { return out }
        if status == COMPRESSION_STATUS_ERROR || n == 0 || out.count > 128 * mb { return nil }
      }
    }
  }

  private struct Marshal {
    let b: [UInt8]
    var at = 0

    init(b: [UInt8]) { self.b = b }

    mutating func next() throws -> UInt8 {
      guard at < b.count else { throw Bad() }
      at += 1
      return b[at - 1]
    }

    mutating func integer() throws -> Int {
      let c = Int(Int8(bitPattern: try next()))
      if c == 0 { return 0 }
      if c > 4 { return c - 5 }
      if c < -4 { return c + 5 }
      var v = c < 0 ? -1 : 0
      for i in 0..<abs(c) {
        v &= ~(255 << (8 * i))
        v |= Int(try next()) << (8 * i)
      }
      return v
    }

    mutating func bytes() throws -> ArraySlice<UInt8> {
      let n = try integer()
      guard n >= 0, at + n <= b.count else { throw Bad() }
      at += n
      return b[(at - n)..<at]
    }

    /// A string, with or without its encoding.
    mutating func string() throws -> ArraySlice<UInt8> {
      var t = try next()
      let ivars = t == UInt8(ascii: "I")
      if ivars { t = try next() }
      guard t == UInt8(ascii: "\"") else { throw Bad() }
      let out = try bytes()
      if ivars {
        for _ in 0..<max(0, try integer()) {
          let k = try next()
          if k == UInt8(ascii: ":") { _ = try bytes() } else if k == UInt8(ascii: ";") { _ = try integer() } else { throw Bad() }
          let v = try next()
          if v == UInt8(ascii: "\"") { _ = try bytes() } else if v == UInt8(ascii: "@") { _ = try integer() } else if v != UInt8(ascii: "T") && v != UInt8(ascii: "F") { throw Bad() }
        }
      }
      return out
    }

    /// The number and the name of a script: read and forgotten.
    mutating func skipSmall() throws {
      guard at < b.count else { throw Bad() }
      let t = b[at]
      if t == UInt8(ascii: "\"") || t == UInt8(ascii: "I") {
        _ = try string()
        return
      }
      at += 1
      if t == UInt8(ascii: "i") || t == UInt8(ascii: "@") {
        _ = try integer()
      } else if t == UInt8(ascii: "l") {
        at += 1
        at += 2 * (try integer())
      } else if t != UInt8(ascii: "0") && t != UInt8(ascii: "T") && t != UInt8(ascii: "F") {
        throw Bad()
      }
    }
  }
}

/// Notices when the game being played writes a save.
final class RetrodexGameWatch {
  private var timer: DispatchSourceTimer?
  private let queue = DispatchQueue(label: "retrodex-saves", qos: .utility)

  func start(_ saves: RetrodexCloudSaves, changed: @escaping () -> Void) {
    stop()
    func signature() -> String { saves.list().map { "\($0.name):\($0.size):\($0.mtime)" }.joined(separator: "|") }
    let t = DispatchSource.makeTimerSource(queue: queue)
    var sent: String?
    var before = ""
    t.schedule(deadline: .now(), repeating: 4)
    t.setEventHandler {
      let now = signature()
      if sent == nil { sent = now }
      // Two equal looks in a row: the game has finished writing.
      if now == before, now != sent {
        sent = now
        changed()
      }
      before = now
    }
    timer = t
    t.resume()
  }

  func stop() {
    timer?.cancel()
    timer = nil
  }
}
