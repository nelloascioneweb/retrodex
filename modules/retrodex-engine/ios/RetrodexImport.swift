import ExpoModulesCore
import Foundation
import UIKit
import UniformTypeIdentifiers
import ZIPFoundation

// Importing games and translation patches from zip files on iPhone: the same
// steps as the Android module (RetrodexEngineModule.kt), with the iOS file
// picker and ZIPFoundation. Not yet on iOS: patches shipped as a Windows
// installer that adapts itself to the game version (AdaptivePatch.kt).
enum RetrodexImport {
  struct Entry {
    let name: String
    let size: Int64
    let entry: ZIPFoundation.Entry
  }

  /// A picked zip made ready by prepareZip (a zip found inside it).
  struct Prepared {
    let url: URL
    let size: Int64
    let inner: String?
    let temp: [URL]
  }

  static var prepared: [String: Prepared] = [:]

  // MARK: - Folders

  static var importCache: URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("import", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  static func newCacheFile() -> URL {
    importCache.appendingPathComponent(UUID().uuidString + ".zip")
  }

  static func url(for uri: String) -> URL {
    if let ready = prepared[uri] { return ready.url }
    if let u = URL(string: uri), u.isFileURL { return u }
    return URL(fileURLWithPath: uri)
  }

  static func release(_ uri: String) {
    guard let ready = prepared.removeValue(forKey: uri) else { return }
    for f in ready.temp { try? FileManager.default.removeItem(at: f) }
  }

  // MARK: - Reading zips

  /// Windows zips without the UTF-8 flag usually use the DOS code page 850
  /// for accents (Re:Union: "Propriétaire.png").
  static let dosLatin1 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosLatin1.rawValue)))

  static func entryName(_ e: ZIPFoundation.Entry) -> String {
    let utf8 = e.path(using: .utf8)
    let name = (utf8.isEmpty || utf8.contains("\u{FFFD}")) ? e.path(using: dosLatin1) : utf8
    return name.replacingOccurrences(of: "\\", with: "/")
  }

  static func open(_ url: URL) throws -> Archive {
    do {
      return try Archive(url: url, accessMode: .read)
    } catch {
      throw Exception(name: "ERR_ZIP_INCOMPLETE", description: "Cannot read the archive: \(error)", code: "ERR_ZIP_INCOMPLETE")
    }
  }

  static func entries(_ archive: Archive) -> [Entry] {
    archive.compactMap { e in
      e.type == .file ? Entry(name: entryName(e), size: Int64(e.uncompressedSize), entry: e) : nil
    }
  }

  static let gameMarkers: Set<String> = ["game.rgssad", "game.rgss2a", "game.rgss3a"]

  /// "game", "mvmz", "installer" or "files", as on Android.
  static func classify(_ names: [String]) -> String {
    let lower = names.map { $0.lowercased() }
    let base = lower.map { $0.split(separator: "/").last.map(String.init) ?? $0 }
    if lower.contains(where: { $0.hasSuffix("js/rmmz_core.js") || $0.hasSuffix("js/rpg_core.js") || $0.hasPrefix("www/") || $0.contains("/www/js/") }) {
      return "mvmz"
    }
    let hasIni = base.contains("game.ini")
    let hasScripts = lower.contains { $0.hasSuffix("data/scripts.rxdata") || $0.hasSuffix("data/scripts.rvdata") || $0.hasSuffix("data/scripts.rvdata2") }
    let hasArchive = base.contains { gameMarkers.contains($0) }
    if hasIni && (hasScripts || hasArchive) || RetrodexNames.find(names) != nil { return "game" }
    if adaptiveDataPrefix(names) != nil { return "files" }
    return onlyInstaller(names) && ownPatchFolder(names) == nil ? "installer" : "files"
  }

  /// A Windows installer without the usual game folders beside it.
  static func onlyInstaller(_ names: [String]) -> Bool {
    let lower = names.map { $0.lowercased() }
    let hasInstaller = lower.contains { $0.hasSuffix(".bat") || $0.hasSuffix(".ps1") || $0.hasSuffix(".cmd") || $0.hasSuffix(".exe") }
    let top: Set<String> = ["data", "graphics", "audio", "fonts", "plugins"]
    let hasGameFolders = lower.contains { n in n.split(separator: "/").dropLast().contains { top.contains(String($0)) } }
    return hasInstaller && !hasGameFolders
  }

  /// Some games (Reborn, Rejuvenation) load the Ruby files of their own "patch"
  /// folder, from "Init" and "Mods". A translation made for it comes with an
  /// installer that only copies that folder: this is the folder it is in ("" =
  /// top), nil when the archive is anything else.
  static func ownPatchFolder(_ names: [String]) -> String? {
    if !onlyInstaller(names) { return nil }
    var best: String?
    for n in names {
      let parts = n.components(separatedBy: "/")
      guard parts.count >= 3, parts[0] != "__MACOSX", let file = parts.last?.lowercased(),
            file.hasSuffix(".rb"), !file.hasPrefix("._"),
            ["init", "mods"].contains(parts[parts.count - 2].lowercased()),
            parts[parts.count - 3].lowercased() == "patch" else { continue }
      let folder = parts.dropLast(3).map { $0 + "/" }.joined()
      if let b = best, b.count <= folder.count { continue }
      best = folder
    }
    return best
  }

  /// Data folder of an installer that adapts the patch to the game version.
  static func adaptiveDataPrefix(_ names: [String]) -> String? {
    let lower = Set(names.map { $0.lowercased() })
    guard let hit = names.first(where: { $0.lowercased().hasSuffix("dati/impronte.txt") }) else { return nil }
    let prefix = String(hit.dropLast("impronte.txt".count))
    let wanted = ["impronte.txt", "regole_codice.txt", "versioni_verificate.txt"]
    return wanted.allSatisfy { lower.contains((prefix + $0).lowercased()) } ? prefix : nil
  }

  static let wrapperExtras: Set<String> = ["txt", "md", "url", "nfo", "htm", "html", "pdf", "rtf", "jpg", "jpeg", "png", "gif", "webp", "lnk", "db"]

  /// The zips inside an archive that holds only zips (plus readmes).
  static func innerZips(_ list: [Entry]) -> [Entry]? {
    let real = list.filter { !$0.name.hasPrefix("__MACOSX/") && !($0.name.split(separator: "/").last ?? "").hasPrefix("._") }
    let zips = real.filter { $0.name.lowercased().hasSuffix(".zip") }
    if zips.isEmpty { return nil }
    let others = real.filter { e in
      let ext = (e.name as NSString).pathExtension.lowercased()
      return !e.name.lowercased().hasSuffix(".zip") && !wrapperExtras.contains(ext)
    }
    return others.isEmpty ? zips : nil
  }

  static func guessLanguage(_ archiveName: String, _ names: [String]) -> String? {
    let inside = names.map { ($0 as NSString).lastPathComponent.lowercased() }
    // Several of these: the game itself lets the player choose the language.
    let languages = "^(english|italian|spanish|french|german|portuguese|chinese|japanese|korean)\\.dat$"
    let choice = Set(inside.filter { $0.range(of: languages, options: .regularExpression) != nil })
    let words = ([archiveName] + (choice.count > 1 ? inside.filter { !choice.contains($0) } : inside)).joined(separator: " ").lowercased()
    let rules: [(String, [String])] = [
      ("ITA", ["ita", "italian", "italiano", "leggimi", "traduzione"]),
      ("ESP", ["esp", "spa", "spanish", "espanol", "español", "leeme", "léeme", "traduccion", "traducción"]),
      ("FRA", ["fra", "fre", "french", "francais", "français", "lisezmoi", "lisez-moi"]),
      ("DEU", ["deu", "ger", "german", "deutsch", "liesmich"]),
      ("POR", ["por", "ptbr", "pt-br", "portuguese", "portugues", "português", "leia-me", "leiame"]),
    ]
    for (code, keys) in rules {
      for k in keys {
        let pattern = "(^|[^a-zà-ü])" + NSRegularExpression.escapedPattern(for: k) + "($|[^a-zà-ü])"
        if words.range(of: pattern, options: .regularExpression) != nil { return code }
      }
    }
    return nil
  }

  static func guessAuthor(_ archiveName: String) -> String? {
    let stem = (archiveName as NSString).deletingPathExtension
    guard let re = try? NSRegularExpression(pattern: "(?i)(?:^|[ _.-])(?:by|di|por|par|von)[ _]+([A-Za-z0-9][A-Za-z0-9_.-]{1,30})"),
          let m = re.firstMatch(in: stem, range: NSRange(stem.startIndex..., in: stem)),
          let r = Range(m.range(at: 1), in: stem) else { return nil }
    return String(stem[r]).trimmingCharacters(in: CharacterSet(charactersIn: "._-"))
  }

  // MARK: - Writing

  static func isDiskFull(_ error: Error) -> Bool {
    let e = error as NSError
    if e.domain == NSCocoaErrorDomain && e.code == NSFileWriteOutOfSpaceError { return true }
    if e.domain == NSPOSIXErrorDomain && (e.code == Int(ENOSPC) || e.code == Int(EDQUOT)) { return true }
    return e.underlyingErrors.contains(where: isDiskFull)
  }

  /// Extracts one entry to [out], creating its folder.
  static func extract(_ archive: Archive, _ entry: ZIPFoundation.Entry, to out: URL) throws {
    let fm = FileManager.default
    try fm.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? fm.removeItem(at: out)
    do {
      try Data().write(to: out)
      let handle = try FileHandle(forWritingTo: out)
      defer { try? handle.close() }
      // Not write(_:): on a full disk it raises an exception that closes the app.
      _ = try archive.extract(entry, skipCRC32: false) { data in try handle.write(contentsOf: data) }
    } catch {
      if isDiskFull(error) {
        throw Exception(name: "ERR_NO_SPACE", description: "Not enough space for \(entry.path)", code: "ERR_NO_SPACE")
      }
      throw Exception(name: "ERR_ZIP_INCOMPLETE", description: "Damaged zip at \(entry.path): \(error)", code: "ERR_ZIP_INCOMPLETE")
    }
  }

  /// True if [url] is inside [root], looking only at the path text ("." and
  /// ".." resolved). Not standardizedFileURL: on a real device it turns
  /// /private/var/... into /var/... only for files that already exist, so the
  /// temporary folder of a patch (tmp is under /private/var) never matched the
  /// files still to be extracted into it (ERR_ZIP_INCOMPLETE on the iPad,
  /// while the simulator, whose folders are not under /private, worked).
  static func isInside(_ url: URL, _ root: URL) -> Bool {
    func clean(_ u: URL) -> String {
      var parts: [Substring] = []
      for c in u.path.split(separator: "/") where c != "." {
        if c == ".." { _ = parts.popLast() } else { parts.append(c) }
      }
      return "/" + parts.joined(separator: "/")
    }
    return clean(url).hasPrefix(clean(root) + "/")
  }

  /// Folder with Game.ini: [dir] or a subfolder, up to 3 levels down.
  static func findGameFolder(_ dir: URL, depth: Int = 0) -> URL? {
    let fm = FileManager.default
    if fm.fileExists(atPath: dir.appendingPathComponent("Game.ini").path) || RetrodexNames.adopt(dir) { return dir }
    if depth == 0 && RetrodexHandheld.isHandheldGame(dir) { return dir }
    if depth >= 3 { return nil }
    let subs = ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
      .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
      .sorted { $0.lastPathComponent < $1.lastPathComponent }
    for s in subs { if let hit = findGameFolder(s, depth: depth + 1) { return hit } }
    return nil
  }

  /// [relative] inside [root], reusing existing names whatever their case.
  static func resolveCaseInsensitive(_ root: URL, _ relative: String) -> URL {
    var dir = root
    for part in relative.split(separator: "/").map(String.init) where !part.isEmpty && part != "." {
      let children = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
      let existing = children.first { $0.lowercased() == part.lowercased() }
      dir = dir.appendingPathComponent(existing ?? part)
    }
    return dir
  }

  static func patchRoot(_ names: [String], game: URL) -> String {
    let fm = FileManager.default
    let here = ((try? fm.contentsOfDirectory(atPath: game.path)) ?? []).map { $0.lowercased() }
    // Uranium.ini here: Uranium.rgssad in the patch is the game's (see RetrodexNames).
    let top = Set(here + here.filter { $0.hasSuffix(".ini") }.map { String($0.dropLast(4)) + ".rgssad" })
      .union(["data", "graphics", "audio", "fonts", "plugins", "game.ini"])
    var prefixes = Set<String>()
    for n in names {
      let parts = n.split(separator: "/").dropLast().map(String.init)
      for i in 0...parts.count { prefixes.insert(parts.prefix(i).map { $0 + "/" }.joined()) }
    }
    func score(_ p: String) -> Int {
      let here = names.filter { $0.hasPrefix(p) }.map { String($0.dropFirst(p.count)) }.filter { rest in
        top.contains((rest.split(separator: "/").first.map(String.init) ?? rest).lowercased())
      }
      // The game's archive says where the game folder is, also when a folder of the
      // patch beside it ("Italiano/Graphics") holds more pictures than "Graphics".
      let archive = here.contains { rest in
        !rest.contains("/") && ["rgssad", "rgss2a", "rgss3a"].contains((rest as NSString).pathExtension.lowercased())
      }
      return here.count * 1000 + (archive ? names.count * 1000 : 0) - p.count
    }
    return prefixes.max { score($0) < score($1) } ?? ""
  }

  /// Turns off the plugin updater some games ship (it would go online).
  /// Renames every file and folder of the game whose name is in decomposed
  /// Unicode (NFD) to the composed form (NFC) the game's scripts use.
  /// Foundation writes file names decomposed on Apple systems ("capitán" is
  /// stored as "capita" + accent): Ruby still opens them (APFS ignores the
  /// difference), but the engine's file list compares the bytes, so images
  /// with accents in the name failed to load ("Unsupported image format",
  /// invisible characters in Opalo). Works on the raw bytes with POSIX calls,
  /// which keep the name exactly as given.
  @discardableResult
  static func composeNames(_ root: URL) -> Int {
    var renamed = 0
    func walk(_ dir: [CChar]) {
      guard let d = opendir(dir) else { return }
      var names: [([CChar], Bool)] = []
      while let e = readdir(d) {
        var nameBytes = withUnsafeBytes(of: e.pointee.d_name) { raw -> [CChar] in
          Array(raw.bindMemory(to: CChar.self).prefix { $0 != 0 })
        }
        if nameBytes == [46] || nameBytes == [46, 46] { continue }
        nameBytes.append(0)
        names.append((nameBytes, e.pointee.d_type == DT_DIR))
      }
      closedir(d)
      let parent = Array(dir.dropLast())
      for (raw, isDir) in names {
        var path = parent + [47] + raw.dropLast()
        path.append(0)
        let name = String(cString: raw)
        let composed = name.precomposedStringWithCanonicalMapping
        if composed != name || Array(name.utf8) != Array(composed.utf8) {
          var target = parent + [47] + Array(composed.utf8CString.dropLast())
          target.append(0)
          var temp = parent + [47] + Array(".retrodex-nfc-\(UUID().uuidString)".utf8CString.dropLast())
          temp.append(0)
          // Through a temporary name: APFS sees both forms as the same file.
          if rename(path, temp) == 0 {
            if rename(temp, target) == 0 { renamed += 1; path = target } else { _ = rename(temp, path) }
          }
        }
        if isDir { walk(path) }
      }
    }
    var root = Array(root.path.precomposedStringWithCanonicalMapping.utf8CString.dropLast())
    root.append(0)
    walk(root)
    return renamed
  }

  static func prepareGame(_ game: URL) {
    RetrodexNames.adopt(game)
    let renamed = composeNames(game)
    if renamed > 0 { print("[retrodex] composed \(renamed) file names (NFC) in \(game.lastPathComponent)") }
    let fm = FileManager.default
    guard let walker = fm.enumerator(at: game, includingPropertiesForKeys: [.fileSizeKey]) else { return }
    for case let f as URL in walker {
      if walker.level > 3 { walker.skipDescendants(); continue }
      guard f.deletingPathExtension().lastPathComponent.lowercased() == "pu_config",
            let size = try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 256 * 1024,
            let text = try? String(contentsOf: f, encoding: .utf8) else { continue }
      var fixed = text.replacingOccurrences(of: "(?m)^(\\s*VERSION_PASTEBIN\\s*=).*$", with: "$1", options: .regularExpression)
      fixed = fixed.replacingOccurrences(of: "(?m)^(\\s*FORCE_VERSION_CHECK\\s*=).*$", with: "$1false", options: .regularExpression)
      if fixed != text { try? fixed.write(to: f, atomically: true, encoding: .utf8) }
    }
  }

  // MARK: - Game metadata (retrodex.json, same file as on Android)

  static func readMeta(_ game: URL) -> [String: Any] {
    guard let data = try? Data(contentsOf: game.appendingPathComponent("retrodex.json")),
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
    return obj
  }

  static func writeMeta(_ game: URL, _ update: (inout [String: Any]) -> Void) {
    var meta = readMeta(game)
    update(&meta)
    if let data = try? JSONSerialization.data(withJSONObject: meta, options: [.prettyPrinted, .sortedKeys]) {
      try? data.write(to: game.appendingPathComponent("retrodex.json"), options: .atomic)
    }
  }

  static func nowMs() -> Double { (Date().timeIntervalSince1970 * 1000).rounded() }

  // MARK: - The module's functions

  static func prepareZip(uri: String, want: String, progress: @escaping (Int64, Int64, String) -> Void) throws -> [String: Any?] {
    release(uri)
    var temp: [URL] = []
    do {
      var current = url(for: uri)
      var length = (try? current.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
      var inner: String? = nil
      // A .rar or .7z, or a zip whose entries use LZMA/XZ/BZip2, becomes a
      // plain zip in the cache first (and so does one found inside a wrapper zip).
      func convertOther() throws {
        guard let out = try RetrodexArchives.convertIfNeeded(current, progress: { done, total in progress(done, total, "unpack") }) else { return }
        temp.append(out)
        current = out
        length = (try? out.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
      }
      for _ in 0..<3 {
        try convertOther()
        // A ROM or a patch picked as a plain file: nothing to open.
        if !RetrodexHandheld.looksLikeZip(current) { break }
        let archive = try open(current)
        let list = entries(archive)
        guard classify(list.map(\.name)) == "files", let candidates = innerZips(list) else { break }
        // The biggest zip, or the one holding what is wanted.
        let sorted = candidates.sorted { $0.size > $1.size }
        var chosen = sorted[0]
        var chosenFile: URL? = nil
        for c in sorted {
          let out = newCacheFile()
          temp.append(out)
          progress(0, c.size, "unpack")
          try extract(archive, c.entry, to: out)
          let kind = classify((try? entries(open(out)).map(\.name)) ?? [])
          let fits = want == "patch" ? (kind == "files" || kind == "installer") : kind == "game"
          if fits || sorted.count == 1 { chosen = c; chosenFile = out; break }
          if chosenFile == nil, c.name == sorted[0].name { chosenFile = out }
        }
        guard let file = chosenFile else { break }
        inner = (chosen.name as NSString).lastPathComponent
        current = file
        length = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
      }
      try convertOther()
      if !temp.isEmpty {
        for f in temp where f != current { try? FileManager.default.removeItem(at: f) }
        prepared[uri] = Prepared(url: current, size: length, inner: inner, temp: [current])
      }
      return ["inner": inner, "size": Double(length), "copied": false]
    } catch {
      for f in temp { try? FileManager.default.removeItem(at: f) }
      throw error
    }
  }

  static func inspectZip(uri: String, name: String) throws -> [String: Any?] {
    let list = entries(try open(url(for: uri)))
    let names = list.map(\.name)
    let inner = prepared[uri]?.inner
    return [
      "kind": classify(names),
      "files": names.count,
      "bytes": Double(list.reduce(Int64(0)) { $0 + $1.size }),
      "language": guessLanguage([name, inner].compactMap { $0 }.joined(separator: " "), names),
      "author": inner.flatMap(guessAuthor) ?? guessAuthor(name),
      "inner": inner,
    ]
  }

  /// Where the game of a picked archive goes.
  static func folder(uri: String, pickedName: String) -> URL {
    let name = prepared[uri]?.inner ?? pickedName
    var folder = (name as NSString).deletingPathExtension
      .replacingOccurrences(of: "[^A-Za-z0-9 ._-]", with: "_", options: .regularExpression)
      .trimmingCharacters(in: .whitespaces)
    if folder.isEmpty { folder = "game" }
    return RetrodexPaths.games.appendingPathComponent(folder, isDirectory: true)
  }

  static func importZip(uri: String, pickedName: String, progress: @escaping (Int64, Int64, Int) -> Void) throws -> String {
    let name = prepared[uri]?.inner ?? pickedName
    let dest = folder(uri: uri, pickedName: pickedName)
    let fm = FileManager.default
    let existed = fm.fileExists(atPath: dest.path)
    do {
      let archive = try open(url(for: uri))
      let list = entries(archive)
      let total = list.reduce(Int64(0)) { $0 + $1.size }
      var done: Int64 = 0, last: Int64 = 0, files = 0
      for e in list where !e.name.hasPrefix("__MACOSX/") {
        let out = dest.appendingPathComponent(e.name)
        guard isInside(out, dest) else {
          throw Exception(name: "ERR_ZIP_INCOMPLETE", description: "Invalid path in archive: \(e.name)", code: "ERR_ZIP_INCOMPLETE")
        }
        try extract(archive, e.entry, to: out)
        done += e.size; files += 1
        if done - last > 8 * 1024 * 1024 { last = done; progress(done, total, files) }
      }
      // Empty folders too: some games need them (Reborn's mkxp.json mounts
      // an empty "patch" folder, and mkxp-z stops if it is missing).
      for e in archive where e.type == .directory {
        let name = entryName(e)
        if name.hasPrefix("__MACOSX/") { continue }
        let out = dest.appendingPathComponent(name, isDirectory: true)
        if isInside(out, dest) { try? fm.createDirectory(at: out, withIntermediateDirectories: true) }
      }
      progress(total, total, files)
    } catch {
      if !existed { try? fm.removeItem(at: dest) }
      throw error
    }
    guard let game = findGameFolder(dest) else {
      if !existed { try? fm.removeItem(at: dest) }
      throw Exception(name: "ERR_NOT_A_GAME", description: "Game.ini not found in the archive", code: "ERR_NOT_A_GAME")
    }
    prepareGame(game)
    writeMeta(game) { meta in
      // Imported again over a patched one: the patch is gone.
      for key in meta.keys where key.hasPrefix("patch") { meta[key] = nil }
      meta["source"] = name
      meta["importedAt"] = nowMs()
      meta["namesComposed"] = true
    }
    return game.path
  }

  static func applyPatch(uri: String, pickedName: String, gamePath: String, progress: @escaping (Int64, Int64, Int) -> Void) throws -> Int {
    let ready = prepared[uri]
    let name = ready?.inner ?? pickedName
    let game = URL(fileURLWithPath: gamePath).standardizedFileURL
    guard FileManager.default.fileExists(atPath: game.appendingPathComponent("Game.ini").path) else {
      throw Exception(name: "ERR_NO_GAME", description: "Game.ini not found in \(gamePath)", code: "ERR_NO_GAME")
    }
    let archive = try open(url(for: uri))
    let list = entries(archive)
    let names = list.map(\.name)
    if let dataPrefix = adaptiveDataPrefix(names) {
      return try applyAdaptivePatch(archive: archive, list: list, prefix: dataPrefix, name: name, pickedName: pickedName,
                                    names: names, game: game, progress: progress)
    }
    if classify(names) == "installer" {
      throw Exception(name: "ERR_PATCH_INSTALLER", description: "The patch is a Windows installer", code: "ERR_PATCH_INSTALLER")
    }
    let own = ownPatchFolder(names)
    let prefix = own ?? patchRoot(names, game: game)
    let total = list.reduce(Int64(0)) { $0 + $1.size }
    var written = 0, done: Int64 = 0, last: Int64 = 0
    for e in list where e.name.hasPrefix(prefix) {
      let relative = String(e.name.dropFirst(prefix.count))
      if relative.isEmpty { continue }
      // Not the installer and its papers.
      if own != nil && !relative.lowercased().hasPrefix("patch/") { continue }
      let out = resolveCaseInsensitive(game, relative)
      guard isInside(out, game) else {
        throw Exception(name: "ERR_ZIP_INCOMPLETE", description: "Invalid path in archive: \(e.name)", code: "ERR_ZIP_INCOMPLETE")
      }
      try extract(archive, e.entry, to: out)
      written += 1; done += e.size
      if done - last > 4 * 1024 * 1024 { last = done; progress(done, total, written) }
    }
    prepareGame(game)
    writeMeta(game) { meta in
      meta["patchName"] = name
      meta["patchFiles"] = written
      meta["patchedAt"] = nowMs()
      meta["patchLanguage"] = guessLanguage("\(pickedName) \(name)", names)
      meta["patchAuthor"] = guessAuthor(name) ?? guessAuthor(pickedName)
    }
    return written
  }

  /// Lines that may say the version, from the readme and changelog of a picked patch.
  static func patchTexts(uri: String) throws -> [String] {
    let file = url(for: uri)
    guard RetrodexHandheld.looksLikeZip(file) else { return [] }
    let archive = try open(file)
    func base(_ e: Entry) -> String { (e.name as NSString).lastPathComponent }
    let papers = entries(archive).filter { e in
      !e.name.hasPrefix("__MACOSX/") && !base(e).hasPrefix("._") && e.name.filter { $0 == "/" }.count <= 2
        && e.size <= Int64(RetrodexVersionFacts.maxPaper) && RetrodexVersionFacts.isPaper(base(e))
    }.sorted { $0.name.utf8.lexicographicallyPrecedes($1.name.utf8) }
    return try papers.prefix(RetrodexVersionFacts.maxPapers).flatMap { e in
      var data = Data()
      _ = try archive.extract(e.entry, skipCRC32: false) { data.append($0) }
      return RetrodexVersionFacts.paperLines(base(e), data)
    }
  }

  /// A patch shipped as a Windows installer that adapts the translation to
  /// the player's game version (RetrodexAdaptivePatch): extracts its data
  /// folder to a temporary folder, runs the installer's steps, removes the copy.
  static func applyAdaptivePatch(archive: Archive, list: [Entry], prefix: String, name: String, pickedName: String,
                                 names: [String], game: URL, progress: @escaping (Int64, Int64, Int) -> Void) throws -> Int {
    let fm = FileManager.default
    let work = fm.temporaryDirectory.appendingPathComponent("adaptive-patch-" + UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: work, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: work) }
    let wanted = list.filter { $0.name.hasPrefix(prefix) && !$0.name.hasSuffix("/") }
    let total = max(Int64(1), wanted.reduce(Int64(0)) { $0 + $1.size })
    var done: Int64 = 0, last: Int64 = 0
    for e in wanted {
      let relative = String(e.name.dropFirst(prefix.count))
      if relative.isEmpty { continue }
      let out = work.appendingPathComponent(relative)
      guard isInside(out, work) else {
        throw Exception(name: "ERR_ZIP_INCOMPLETE", description: "Invalid path in archive: \(e.name)", code: "ERR_ZIP_INCOMPLETE")
      }
      try extract(archive, e.entry, to: out)
      done += e.size
      // The extraction is the first half of the bar, adapting the game the second.
      if done - last > 2 * 1024 * 1024 { last = done; progress(done / 2, total, 0) }
    }
    let steps = ["scripts", "messages", "maps", "pictures", "writing"]
    let resolve: (String) -> URL = { relative in resolveCaseInsensitive(game, relative) }
    let patch = RetrodexAdaptivePatch(game: game, data: work, resolve: resolve) { (step: String) in
      guard let i = steps.firstIndex(of: step) else { return }
      let share: Double = 0.5 + 0.5 * Double(i + 1) / Double(steps.count + 1)
      let at: Int64 = Int64(Double(total) * share)
      progress(at, total, 0)
    }
    let result: RetrodexAdaptivePatch.Result
    do {
      result = try patch.install()
    } catch let stop as RetrodexAdaptivePatch.Stop {
      throw Exception(name: stop.code, description: stop.message, code: stop.code)
    }
    progress(total, total, result.filesChanged)
    prepareGame(game)
    writeMeta(game) { meta in
      meta["patchName"] = name
      meta["patchFiles"] = result.filesChanged
      meta["patchedAt"] = nowMs()
      meta["patchUnknownSentences"] = result.unknownSentences
      meta["patchNotes"] = result.notes
      meta["patchLanguage"] = guessLanguage(name, names)
      meta["patchAuthor"] = guessAuthor(name)
    }
    print("[retrodex] adaptive patch \(name): version=\(result.version ?? "-") ready=\(result.readyFiles) files=\(result.filesChanged) unknown=\(result.unknownSentences) notes=\(result.notes)")
    return result.filesChanged
  }

  static func deleteGame(path: String) throws {
    let target = URL(fileURLWithPath: path).standardizedFileURL
    let root = RetrodexPaths.games.standardizedFileURL
    var top = target
    while top.deletingLastPathComponent().standardizedFileURL.path != root.path {
      let parent = top.deletingLastPathComponent()
      if parent.path == top.path || parent.path.count < root.path.count {
        throw Exception(name: "ERR_NO_GAME", description: "Not an installed game: \(path)", code: "ERR_NO_GAME")
      }
      top = parent
    }
    let game = findGameFolder(top) ?? top
    // The saves become a safety copy: adding the game again offers it.
    if let saves = try? RetrodexEngineModule.cloudSaves(game.path) {
      do {
        try saves.snapshot()
      } catch {
        // No space left, maybe the reason for deleting: the pictures go first.
        try? FileManager.default.removeItem(at: game.appendingPathComponent("Graphics"))
        try saves.snapshot()
      }
    }
    let saveDir = try RetrodexPaths.saveDir(for: game), art = RetrodexArt.dir(game)
    let own = RetrodexPaths.saveFolders.isOwn(game)
    // The game first: if that fails its saves stay.
    try FileManager.default.removeItem(at: top)
    if own {
      try? FileManager.default.removeItem(at: saveDir)
      try? FileManager.default.removeItem(at: art)
    }
  }

  /// The folder of every installed game.
  static func installedGames() -> [URL] {
    ((try? FileManager.default.contentsOfDirectory(at: RetrodexPaths.games, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
      .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
      .sorted { $0.lastPathComponent.lowercased() < $1.lastPathComponent.lowercased() }
      .compactMap { findGameFolder($0) }
  }
}

/// The system file picker, for one .zip (copied into the app's sandbox).
final class RetrodexZipPicker: NSObject, UIDocumentPickerDelegate {
  static var current: RetrodexZipPicker?
  private let promise: Promise

  init(promise: Promise) { self.promise = promise }

  static func present(from vc: UIViewController?, promise: Promise) {
    guard let vc else {
      promise.reject("ERR_NO_SCREEN", "No screen to show the file picker")
      return
    }
    // Any file: .rar/.7z, ROMs and ROM patches have no common type. What a
    // file is comes from its first bytes once it is picked.
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
    picker.allowsMultipleSelection = false
    let delegate = RetrodexZipPicker(promise: promise)
    current = delegate
    picker.delegate = delegate
    RetrodexPickers.show(picker, over: vc) {
      guard current === delegate else { return }
      current = nil
      promise.reject("ERR_NO_SCREEN", "The file picker did not open")
    }
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    defer { RetrodexZipPicker.current = nil }
    guard let url = urls.first else { promise.resolve(nil); return }
    // Keep our own copy: the picker's one can be removed by the system.
    let dest = RetrodexImport.importCache.appendingPathComponent(UUID().uuidString, isDirectory: true)
      .appendingPathComponent(url.lastPathComponent)
    do {
      try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
      try FileManager.default.moveItem(at: url, to: dest)
    } catch {
      promise.reject("ERR_PICK", "Cannot read the chosen file: \(error.localizedDescription)")
      return
    }
    let size = (try? dest.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    promise.resolve(["uri": dest.absoluteString, "name": url.lastPathComponent, "size": Double(size)])
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    promise.resolve(nil)
    RetrodexZipPicker.current = nil
  }
}
