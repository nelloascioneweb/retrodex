import ExpoModulesCore
import Foundation
import UIKit
import ZIPFoundation

// GBA, GB/GBC and DS games on iPhone: the same rules as the Android
// Handheld.kt and the handheld part of RetrodexEngineModule.kt.
//
// A handheld game is a folder in the games directory holding one ROM file
// ("game.gba", "game.nds"…) and retrodex.json with "system" set. The ROM
// comes from the player (raw or inside a zip): Retrodex never ships one.
// A ROM hack patch (IPS/UPS/BPS/xdelta) is applied in place, after checking
// that the ROM is the one the patch was made for.
enum RetrodexHandheld {
  static let romSystems = ["gba": "gba", "gb": "gb", "gbc": "gbc", "sgb": "gb", "nds": "nds"]
  static let patchExtensions: Set<String> = ["ips", "ups", "bps", "xdelta", "xdelta3", "vcdiff"]
  static let saveExtensions: Set<String> = ["sav", "srm", "dsv", "sa1"]
  static let maxSaveBytes = 16 * 1024 * 1024
  static let sramFile = "game.sav"

  static func ext(_ name: String) -> String { (name as NSString).pathExtension.lowercased() }
  static func systemOf(_ name: String) -> String? { romSystems[ext(name)] }
  static func isPatchName(_ name: String) -> Bool { patchExtensions.contains(ext(name)) }
  static func isRomSystem(_ s: String?) -> Bool { s.map { Set(romSystems.values).contains($0) } ?? false }

  static func isJunk(_ name: String) -> Bool {
    name.hasPrefix("__MACOSX/") || (name.split(separator: "/").last.map(String.init) ?? name).hasPrefix("._")
  }

  /// The player's cheats (src/lib/cheats/core.ts), which RetrodexEmulator.mm reads too.
  static func cheatsFile(_ dir: URL) -> URL { dir.appendingPathComponent("cheats.txt") }

  static func isHandheldGame(_ dir: URL) -> Bool {
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else { return false }
    return isRomSystem(RetrodexImport.readMeta(dir)["system"] as? String)
  }

  /// An RPG Maker game (Game.ini) or a GBA/DS game.
  static func isGameDir(_ dir: URL) -> Bool {
    FileManager.default.fileExists(atPath: dir.appendingPathComponent("Game.ini").path) || isHandheldGame(dir)
  }

  static func head(_ url: URL, _ n: Int) -> Data {
    guard let h = try? FileHandle(forReadingFrom: url) else { return Data() }
    defer { try? h.close() }
    return (try? h.read(upToCount: n)) ?? Data()
  }

  static func looksLikeZip(_ url: URL) -> Bool {
    let h = head(url, 4)
    return h.count >= 2 && h[0] == 0x50 && h[1] == 0x4B
  }

  /// The ROM in a list of zip entries (the largest, if several).
  static func romEntry(_ list: [RetrodexImport.Entry]) -> RetrodexImport.Entry? {
    list.filter { !isJunk($0.name) && systemOf($0.name) != nil }.max { $0.size < $1.size }
  }

  static func patchEntry(_ list: [RetrodexImport.Entry]) -> RetrodexImport.Entry? {
    list.filter { !isJunk($0.name) && isPatchName($0.name) }.max { $0.size < $1.size }
  }

  // MARK: - Names and headers

  /// "v1.0.9", "4.0.3b", "patch 2". A number on its own stays: it can be the game's ("Black 2").
  private static let versions =
    "(?<![a-z0-9])((v\\d+([._]\\d+)*|\\d+(\\.\\d+)+)[a-z]?|(patch|rev|beta|alpha|rc)[\\s_-]+\\d+)(?![a-z0-9])"
  private static let noise = try! NSRegularExpression(
    pattern: "^(rc\\d*|beta\\d*|alpha\\d*|official|patch(ed)?|final|full|" +
      "en|eng|english|it|ita|es|esp|fr|fre|de|ger|jp|jpn|usa|eur|europe|u|e|j|rom|hack|romhack|version|ver)$",
    options: [.caseInsensitive])

  /// A readable title from a file name: "boundless-black-2-v1.0.9.xdelta" ->
  /// "Boundless black 2"; tags in brackets and version numbers are dropped.
  static func titleFromName(_ fileName: String) -> String {
    var base = ((fileName.split(separator: "/").last.map(String.init) ?? fileName) as NSString).deletingPathExtension
    base = base.replacingOccurrences(of: "[\\[(][^\\])]*[\\])]", with: " ", options: .regularExpression)
    base = base.replacingOccurrences(of: "^\\d{3,5}\\s*-\\s*", with: "", options: .regularExpression)
    base = base.replacingOccurrences(of: versions, with: " ", options: [.regularExpression, .caseInsensitive])
    let words = base.components(separatedBy: CharacterSet(charactersIn: " \t_-.")).filter { !$0.isEmpty }
    var kept = words.filter { w in noise.firstMatch(in: w, range: NSRange(w.startIndex..., in: w)) == nil }
    if kept.isEmpty { kept = words }
    let title = kept.joined(separator: " ").trimmingCharacters(in: .whitespaces)
    if title == title.lowercased(), let first = title.first { return first.uppercased() + title.dropFirst() }
    return title
  }

  struct RomHeader { let title: String; let code: String }

  private static func ascii(_ h: [UInt8], _ at: Int, _ n: Int) -> String {
    String(h[at..<min(at + n, h.count)].filter { $0 >= 32 && $0 <= 126 }.map { Character(UnicodeScalar($0)) })
      .trimmingCharacters(in: .whitespaces)
  }

  /// The title of a ROM: its file's name, with the short names some hacks are given written in full.
  static func romTitle(_ fileName: String, _ code: String) -> String {
    let title = titleFromName(fileName)
    guard code == "IMWE" else { return title }
    return title.replacingOccurrences(of: "\\bBB2\\b", with: "Boundless Black 2", options: [.regularExpression, .caseInsensitive])
  }

  /// Words of the game's own text that tell the language.
  private static let common: [(String, Set<String>)] = [
    ("ITA", ["che", "non", "sono", "della", "anche"]),
    ("ESP", ["que", "los", "pero", "para", "muy"]),
    ("FRA", ["les", "est", "vous", "dans", "pour"]),
    ("DEU", ["und", "der", "ist", "nicht", "das"]),
  ]

  /// Language of a DS Black, White, Black 2 or White 2, translations by fans
  /// too, from the words of the game: the file's name often does not say it.
  /// Nil when it is English or cannot be read.
  static func romLanguage(_ rom: URL, _ system: String) -> String? {
    guard system == "nds", let f = try? FileHandle(forReadingFrom: rom) else { return nil }
    defer { try? f.close() }
    struct Unreadable: Error {}
    func read(_ at: Int, _ n: Int) throws -> [UInt8] {
      guard at >= 0, n >= 0, n <= 8 << 20 else { throw Unreadable() }
      try f.seek(toOffset: UInt64(at))
      let b = [UInt8](try f.read(upToCount: n) ?? Data())
      guard b.count == n else { throw Unreadable() }
      return b
    }
    func u16(_ b: [UInt8], _ at: Int) throws -> Int {
      guard at >= 0, at + 2 <= b.count else { throw Unreadable() }
      return Int(b[at]) | Int(b[at + 1]) << 8
    }
    func u32(_ b: [UInt8], _ at: Int) throws -> Int { try u16(b, at) | (try u16(b, at + 2)) << 16 }
    do {
      let head = try read(0, 0x50)
      let code = ascii(head, 0x0C, 4)
      guard code.hasPrefix("IR") || code == "IMWE" else { return nil }
      // The names of files and folders, down to a/0/0/2.
      let names = try read(try u32(head, 0x40), try u32(head, 0x44))
      var id = 0xF000
      for want in ["a", "0", "0", "2"] {
        let dir = (id & 0xfff) * 8
        var at = try u32(names, dir)
        var file = try u16(names, dir + 4)
        id = -1
        while id < 0 {
          guard at < names.count else { throw Unreadable() }
          let n = Int(names[at] & 0x7f), folder = names[at] > 0x7f
          guard n > 0, at + 1 + n <= names.count else { return nil }
          let found = Array(names[(at + 1)..<(at + 1 + n)]) == Array(want.utf8)
          at += 1 + n
          if found { id = folder ? try u16(names, at) : file }
          if folder { at += 2 } else { file += 1 }
        }
      }
      let place = try read(try u32(head, 0x48) + id * 8, 8)
      let from = try u32(place, 0)
      let pack = try read(from, try u32(place, 4) - from)
      let second = 16 + (try u32(pack, 20))
      let data = second + (try u32(pack, second + 4)) + 8
      var all: [UInt16] = []
      for t in 0..<min(try u16(pack, 24), 40) {
        let start = data + (try u32(pack, 28 + t * 8))
        let lines = start + (try u32(pack, start + 12))
        for i in 0..<(try u16(pack, start + 2)) {
          var at = lines + (try u32(pack, lines + 4 + i * 8))
          var key = (0x7C89 + i * 0x2983) & 0xffff
          for _ in 0..<(try u16(pack, lines + 8 + i * 8)) {
            all.append(UInt16((try u16(pack, at)) ^ key))
            key = ((key << 3) | (key >> 13)) & 0xffff
            at += 2
          }
          all.append(32)
        }
      }
      let words = String(decoding: all, as: UTF16.self).lowercased().split { !$0.isLetter }.map(String.init)
      let count = common.map { l in (l.0, words.filter { l.1.contains($0) }.count) }.sorted { $0.1 > $1.1 }
      return count[0].1 >= 50 && count[0].1 > 2 * count[1].1 ? count[0].0 : nil
    } catch {
      return nil // a ROM made another way
    }
  }

  /// A DS ROM as it is on the cartridge, with its first 2 KB (secure area)
  /// encrypted: it plays, but patches are made for the usual decrypted copies.
  static func isEncrypted(_ rom: URL, _ system: String) -> Bool {
    let h = [UInt8](head(rom, 0x4008))
    // Only programs that start at 0x4000 have a secure area.
    guard system == "nds", h.count == 0x4008, h[0x20..<0x24].elementsEqual([0, 0x40, 0, 0]) else { return false }
    let start = h[0x4000...]
    return !start.elementsEqual([0xFF, 0xDE, 0xFF, 0xE7, 0xFF, 0xDE, 0xFF, 0xE7]) && start.contains { $0 != 0 }
  }

  /// Checks the header of a ROM file; nil when it is not a ROM of [system].
  static func checkHeader(_ rom: URL, _ system: String) -> RomHeader? {
    let h = [UInt8](head(rom, 0x200))
    guard h.count >= 0x160 else { return nil }
    switch system {
    case "gba": // fixed value 0x96 at 0xB2 in every GBA cartridge header
      return h[0xB2] == 0x96 ? RomHeader(title: ascii(h, 0xA0, 12), code: ascii(h, 0xAC, 4)) : nil
    case "gb", "gbc": // start of the Nintendo logo at 0x104
      return h[0x104] == 0xCE && h[0x105] == 0xED ? RomHeader(title: ascii(h, 0x134, 11), code: ascii(h, 0x13F, 4)) : nil
    case "nds": // CRC16 of the Nintendo logo, always 0xCF56, at 0x15C
      return h[0x15C] == 0x56 && h[0x15D] == 0xCF ? RomHeader(title: ascii(h, 0, 12), code: ascii(h, 0x0C, 4)) : nil
    default:
      return nil
    }
  }

  /// The 32x32 icon of a DS game (banner), scaled up 4 times without
  /// blurring, written as PNG. Returns false when the ROM has no banner.
  @discardableResult
  static func writeNdsIcon(_ rom: URL, _ dest: URL) -> Bool {
    guard let f = try? FileHandle(forReadingFrom: rom) else { return false }
    defer { try? f.close() }
    guard (try? f.seek(toOffset: 0x68)) != nil, let b = try? f.read(upToCount: 4), b.count == 4 else { return false }
    let offset = UInt64(b[0]) | UInt64(b[1]) << 8 | UInt64(b[2]) << 16 | UInt64(b[3]) << 24
    let size = (try? FileManager.default.attributesOfItem(atPath: rom.path)[.size] as? NSNumber)?.uint64Value ?? 0
    guard offset > 0, offset + 0x240 <= size, (try? f.seek(toOffset: offset)) != nil,
          let bannerData = try? f.read(upToCount: 0x240), bannerData.count == 0x240 else { return false }
    let banner = [UInt8](bannerData)
    var palette = [UInt32](repeating: 0, count: 16)
    for i in 1..<16 {
      let c = UInt32(banner[0x220 + i * 2]) | UInt32(banner[0x221 + i * 2]) << 8
      let r = (c & 31) * 255 / 31, g = ((c >> 5) & 31) * 255 / 31, bl = ((c >> 10) & 31) * 255 / 31
      palette[i] = 0xFF00_0000 | r << 16 | g << 8 | bl
    }
    let scale = 4, side = 32 * scale
    var pixels = [UInt32](repeating: 0, count: side * side)
    for tile in 0..<16 {
      for i in 0..<32 {
        let byte = banner[0x20 + tile * 32 + i]
        for half in 0..<2 {
          let color = palette[Int((byte >> (half * 4)) & 15)]
          let px = (tile % 4) * 8 + (i % 4) * 2 + half
          let py = (tile / 4) * 8 + i / 4
          for dy in 0..<scale { for dx in 0..<scale { pixels[(py * scale + dy) * side + px * scale + dx] = color } }
        }
      }
    }
    if pixels.allSatisfy({ $0 == 0 }) { return false }
    let space = CGColorSpaceCreateDeviceRGB()
    let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    guard let ctx = pixels.withUnsafeMutableBytes({ raw in
      CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: space, bitmapInfo: info)
    }), let image = ctx.makeImage(), let png = UIImage(cgImage: image).pngData() else { return false }
    try? FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
    return (try? png.write(to: dest, options: .atomic)) != nil
  }

  // MARK: - Inspect and import

  /// What a picked file holds when it is a ROM or a ROM hack patch (raw, or
  /// in a zip); nil for anything else (RPG Maker checks then run).
  static func inspect(uri: String, name: String) throws -> [String: Any?]? {
    let url = RetrodexImport.url(for: uri)
    let inner = RetrodexImport.prepared[uri]?.inner
    if looksLikeZip(url) {
      let list = RetrodexImport.entries(try RetrodexImport.open(url))
      if let e = romEntry(list) {
        return ["kind": "rom", "system": systemOf(e.name), "files": list.count, "bytes": Double(e.size),
                "inner": inner, "title": titleFromName(e.name)]
      }
      if let e = patchEntry(list) {
        return ["kind": "rompatch", "files": list.count, "bytes": Double(e.size), "inner": inner, "title": titleFromName(e.name)]
      }
      return nil
    }
    let display = inner ?? name
    if let system = systemOf(display) {
      return ["kind": "rom", "system": system, "files": 1, "bytes": 0.0, "inner": inner, "title": titleFromName(display)]
    }
    let h = [UInt8](head(url, 8))
    if isPatchName(display) || h.withUnsafeBufferPointer({ rdx_patch_detect($0.baseAddress, $0.count) }) != RDX_PATCH_NONE {
      return ["kind": "rompatch", "files": 1, "bytes": 0.0, "inner": inner, "title": titleFromName(display)]
    }
    // Not a zip and not something Retrodex knows.
    return ["kind": "files", "files": 1, "bytes": 0.0, "inner": inner]
  }

  /// Copies [source] (a raw file, or [entry] of the zip [archive]) to [dest].
  private static func copySource(_ source: URL, entry: RetrodexImport.Entry?, archive: Archive?, to dest: URL,
                                 progress: (Int64) -> Void) throws {
    let fm = FileManager.default
    try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
    if let entry, let archive {
      try RetrodexImport.extract(archive, entry.entry, to: dest)
      progress(entry.size)
    } else {
      try? fm.removeItem(at: dest)
      try fm.copyItem(at: source, to: dest)
      progress((try? dest.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0)
    }
  }

  /// Imports a ROM (raw or zipped) into a new game folder; nil when [uri]
  /// holds no ROM.
  static func importRom(uri: String, pickedName: String, progress: @escaping (Int64, Int64, Int) -> Void) throws -> String? {
    let url = RetrodexImport.url(for: uri)
    let name = RetrodexImport.prepared[uri]?.inner ?? pickedName
    var archive: Archive? = nil
    var entry: RetrodexImport.Entry? = nil
    let romName: String
    if looksLikeZip(url) {
      let a = try RetrodexImport.open(url)
      guard let e = romEntry(RetrodexImport.entries(a)) else { return nil }
      archive = a
      entry = e
      romName = (e.name as NSString).lastPathComponent
    } else {
      guard systemOf(name) != nil else { return nil }
      romName = name
    }
    guard let system = systemOf(romName) else { return nil }
    let title = titleFromName(romName)
    var base = title.replacingOccurrences(of: "[^A-Za-z0-9 ._-]", with: "_", options: .regularExpression)
      .trimmingCharacters(in: .whitespaces)
    if base.isEmpty { base = "game" }
    let fm = FileManager.default
    var dest = RetrodexPaths.games.appendingPathComponent(base, isDirectory: true)
    var n = 2
    while fm.fileExists(atPath: dest.path) {
      dest = RetrodexPaths.games.appendingPathComponent("\(base) \(n)", isDirectory: true)
      n += 1
    }
    let rom = dest.appendingPathComponent("game.\(system == "gb" ? "gb" : system)")
    let total = entry?.size ?? ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0)
    do {
      try copySource(url, entry: entry, archive: archive, to: rom) { done in progress(done, total, 1) }
      guard let header = checkHeader(rom, system) else {
        throw Exception(name: "ERR_NOT_A_ROM", description: "\(romName) is not a valid \(system) ROM", code: "ERR_NOT_A_ROM")
      }
      var ok: Int32 = 0
      let crc = rdx_file_crc32(rom.path, &ok)
      if system == "nds" { writeNdsIcon(rom, dest.appendingPathComponent("cover.png")) }
      RetrodexImport.writeMeta(dest) { m in
        m["system"] = system
        m["rom"] = rom.lastPathComponent
        m["title"] = romTitle(romName, header.code)
        m["patchLanguage"] = romLanguage(rom, system)
        m["romTitle"] = header.title
        m["romCode"] = header.code
        m["romCrc"] = String(format: "%08X", crc)
        m["source"] = romName
        m["importedAt"] = RetrodexImport.nowMs()
      }
    } catch {
      try? fm.removeItem(at: dest)
      throw error
    }
    return dest.path
  }

  /// Applies a ROM hack patch (IPS/UPS/BPS/xdelta) to an imported ROM. A
  /// patch made for another ROM is refused (ERR_ROM_WRONG or
  /// ERR_ROM_ALREADY_PATCHED, ERR_ROM_ENCRYPTED) and the game is left as it was.
  static func applyRomPatch(uri: String, pickedName: String, game: URL, progress: @escaping (Int64, Int64, Int) -> Void) throws -> Int {
    let meta = RetrodexImport.readMeta(game)
    let system = meta["system"] as? String ?? ""
    let rom = game.appendingPathComponent(meta["rom"] as? String ?? "")
    let fm = FileManager.default
    guard fm.fileExists(atPath: rom.path) else {
      throw Exception(name: "ERR_NO_GAME", description: "ROM missing in \(game.path)", code: "ERR_NO_GAME")
    }
    let url = RetrodexImport.url(for: uri)
    let name = RetrodexImport.prepared[uri]?.inner ?? pickedName
    // The patch as a plain file in the cache.
    let patchFile = RetrodexImport.importCache.appendingPathComponent("patch-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: patchFile) }
    var patchName = name
    if looksLikeZip(url) {
      let a = try RetrodexImport.open(url)
      guard let e = patchEntry(RetrodexImport.entries(a)) else {
        throw Exception(name: "ERR_NOT_A_PATCH", description: "No ROM patch in \(name)", code: "ERR_NOT_A_PATCH")
      }
      try RetrodexImport.extract(a, e.entry, to: patchFile)
      patchName = (e.name as NSString).lastPathComponent
    } else {
      try fm.copyItem(at: url, to: patchFile)
    }
    let h = [UInt8](head(patchFile, 8))
    let format = h.withUnsafeBufferPointer { rdx_patch_detect($0.baseAddress, $0.count) }
    guard format != RDX_PATCH_NONE else {
      throw Exception(name: "ERR_NOT_A_PATCH", description: "Unknown patch format: \(name)", code: "ERR_NOT_A_PATCH")
    }
    progress(0, 1, 0)
    let out = game.appendingPathComponent(rom.lastPathComponent + ".patched")
    var err = [CChar](repeating: 0, count: 512)
    let result = format == RDX_PATCH_VCDIFF
      ? rdx_xdelta_apply(rom.path, patchFile.path, out.path, &err, err.count)
      : rdx_rompatch_apply(rom.path, patchFile.path, out.path, &err, err.count)
    if result != 0 {
      try? fm.removeItem(at: out)
      let text = String(cString: err)
      let kind = text.split(separator: ":", maxSplits: 1).first.map(String.init) ?? ""
      let code: String
      switch kind {
      case "wrong", "source": code = isEncrypted(rom, system) ? "ERR_ROM_ENCRYPTED" : "ERR_ROM_WRONG"
      case "already": code = "ERR_ROM_ALREADY_PATCHED"
      case "patch": code = "ERR_PATCH_DAMAGED"
      default: code = "ERR_PATCH_IO"
      }
      throw Exception(name: code, description: text, code: code)
    }
    guard checkHeader(out, system) != nil else {
      try? fm.removeItem(at: out)
      throw Exception(name: "ERR_PATCH_DAMAGED", description: "The patched file is not a \(system) ROM", code: "ERR_PATCH_DAMAGED")
    }
    try fm.removeItem(at: rom)
    try fm.moveItem(at: out, to: rom)
    progress(1, 1, 1)
    if system == "nds" { writeNdsIcon(rom, game.appendingPathComponent("cover.png")) }
    var ok: Int32 = 0
    let crc = rdx_file_crc32(rom.path, &ok)
    let formatName = ["", "IPS", "UPS", "BPS", "VCDIFF"][Int(format.rawValue)]
    RetrodexImport.writeMeta(game) { m in
      // The hack's name, unless the player already renamed the game.
      if (m["renamed"] as? Bool) != true { m["title"] = titleFromName(patchName) }
      m["patchLanguage"] = romLanguage(rom, system)
      m["patchName"] = patchName
      m["patchSource"] = pickedName
      m["patchFormat"] = formatName
      m["romCrc"] = String(format: "%08X", crc)
      m["patchedAt"] = RetrodexImport.nowMs()
    }
    return 1
  }

  // MARK: - Cartridge saves

  /// "<title>.sav", the name PC emulators look for next to the ROM.
  static func exportName(_ game: URL) -> String {
    let title = RetrodexImport.readMeta(game)["title"] as? String ?? game.lastPathComponent
    let clean = title.replacingOccurrences(of: "[\\\\/:*?\"<>|]", with: "", options: .regularExpression)
      .trimmingCharacters(in: .whitespaces)
    return (clean.isEmpty ? "game" : clean) + ".sav"
  }

  static func cartridgeSave(_ game: URL) -> URL? {
    guard let sram = try? RetrodexPaths.saveDir(for: game).appendingPathComponent(sramFile) else { return nil }
    let size = (try? sram.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    return size > 0 ? sram : nil
  }

  private static let desmumeMarker = Array("|<--Snip above here to create a raw sav by excluding this DeSmuME savedata footer:".utf8)

  /// Drops the footer DeSmuME (and DraStic) append to .dsv saves.
  static func stripDesmumeFooter(_ data: Data) -> Data {
    let bytes = [UInt8](data), m = desmumeMarker
    guard bytes.count >= m.count else { return data }
    var i = bytes.count - m.count
    let stop = max(0, bytes.count - 256)
    while i >= stop {
      if Array(bytes[i..<i + m.count]) == m { return data.prefix(i) }
      i -= 1
    }
    return data
  }

  /// Sizes of the memory of a cartridge; some emulators add the clock after it.
  private static let saveSizes: Set<Int> = [512, 8 << 10, 32 << 10, 64 << 10, 128 << 10, 256 << 10, 512 << 10, 1 << 20, 2 << 20, 4 << 20, 8 << 20]
  private static let clockSizes = [0, 16, 44, 48]

  private static func isZipData(_ data: Data) -> Bool { data.prefix(4).elementsEqual([0x50, 0x4B, 3, 4]) }

  private static func plainSave(_ name: String, _ data: Data) -> Data? {
    guard !data.isEmpty, data.count <= maxSaveBytes, !isZipData(data) else { return nil }
    let save = Data(stripDesmumeFooter(data))
    if saveExtensions.contains(ext(name)) { return save.isEmpty ? nil : save }
    if systemOf(name) != nil || isPatchName(name) { return nil }
    return clockSizes.contains { saveSizes.contains(save.count - $0) } ? save : nil
  }

  /// The cartridge save in a picked file, or nil. Not only by its name: some
  /// emulators export it without an extension, or it comes inside a zip.
  /// The same rules as Handheld.cartridgeSave on Android.
  static func cartridgeSave(in url: URL) -> Data? {
    let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    guard size > 0, size <= maxSaveBytes, let data = try? Data(contentsOf: url) else { return nil }
    guard isZipData(data) else { return plainSave(url.lastPathComponent, data) }
    guard let archive = try? RetrodexImport.open(url) else { return nil }
    var guesses: [Data] = []
    for e in RetrodexImport.entries(archive) where !isJunk(e.name) && e.size > 0 && e.size <= Int64(maxSaveBytes) {
      var inside = Data()
      guard (try? archive.extract(e.entry, consumer: { inside.append($0) })) != nil,
            let save = plainSave(e.name, inside) else { continue }
      if saveExtensions.contains(ext(e.name)) { return save }
      guesses.append(save)
    }
    return guesses.count == 1 ? guesses[0] : nil
  }

  /// Imports one cartridge save made by another emulator. The previous one
  /// is kept among the safety copies. A good file that cannot be written (a full
  /// phone) is an error of its own, not a wrong file.
  static func importCartridgeSave(_ urls: [URL], game: URL) throws -> [String: [String]] {
    var imported: [String] = []
    var skipped: [String] = []
    for url in urls {
      let name = url.lastPathComponent
      // One game has one cartridge save: the first valid file only.
      guard imported.isEmpty, let data = cartridgeSave(in: url) else {
        skipped.append(name)
        continue
      }
      try RetrodexEngineModule.cloudSaves(game.path).replace([(sramFile, data)])
      imported.append(name)
    }
    return ["imported": imported, "skipped": skipped]
  }

  // MARK: - Playing

  static func launch(_ dir: URL, ended: (() -> Void)?) throws {
    let meta = RetrodexImport.readMeta(dir)
    let system = meta["system"] as? String ?? "gba"
    let rom = dir.appendingPathComponent(meta["rom"] as? String ?? "")
    guard FileManager.default.fileExists(atPath: rom.path) else {
      throw Exception(name: "ERR_NO_GAME", description: "ROM missing in \(dir.path)", code: "ERR_NO_GAME")
    }
    // "Report a problem" in the game menu saves the report for this game.
    RetrodexInGameMenu.gamePath = dir.path
    var error: NSString?
    let saves = try RetrodexPaths.saveDir(for: dir)
    let started = RetrodexEmulator.launchRom(rom.path, system: system, title: meta["title"] as? String ?? dir.lastPathComponent,
                                             saveDir: saves.path, completion: ended, error: &error)
    if !started {
      throw Exception(name: "ERR_EMU_START", description: (error as String?) ?? "The emulator could not start", code: "ERR_EMU_START")
    }
  }
}
