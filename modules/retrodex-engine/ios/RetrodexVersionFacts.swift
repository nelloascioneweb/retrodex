import Foundation

/// What the files of a game say about its version: the lines, not their
/// meaning, which src/versions.ts decides for every device. The rules are
/// explained in VersionFacts.java and must give the same lines. Foundation
/// only: test/cloud/main.swift uses it too.
enum RetrodexVersionFacts {
  static let maxPaper = 256 * 1024
  static let maxPapers = 6
  private static let codePattern = regex(#"^[A-Za-z0-9_:.@$]*version[A-Za-z0-9_]*[ \t]*=(?![=~>])[^"']*["'][^"']*[0-9]"#)
  private static let paperPattern = regex(#"^version(\.txt)?$|(read[ _-]?me|leggimi|leeme|change[ _-]?log|patch[ _-]?notes|novit).*\.(txt|md)$"#)
  private static let numberPattern = regex(#"[0-9]\.[0-9]"#)

  private static func regex(_ pattern: String) -> NSRegularExpression {
    // The patterns above are constants: one that does not compile fails every test.
    try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
  }

  private static func matches(_ r: NSRegularExpression, _ text: String) -> Bool {
    r.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
  }

  static func isPaper(_ name: String) -> Bool { matches(paperPattern, name) }

  /// Split on bytes: for Swift "\r\n" is one letter.
  private static func lines(_ data: Data) -> [String] {
    let text = String(decoding: data, as: UTF8.self)
      .replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    return text.components(separatedBy: "\n")
  }

  static func code(_ game: URL) throws -> [String] {
    var out: [String] = []
    if let scripts = RetrodexFingerprint.scriptsFile(game) {
      for c in RetrodexFingerprint.codes([UInt8](try Data(contentsOf: scripts))) ?? [] { codeLines(Data(c), &out) }
    }
    for name in ["Scripts", "Data/Scripts"] {
      guard let folder = RetrodexFingerprint.child(game, name) else { continue }
      var files: [(String, URL)] = []
      RetrodexFingerprint.rubyFiles(folder, "", &files, 0)
      for (_, url) in files.sorted(by: { $0.0.utf8.lexicographicallyPrecedes($1.0.utf8) }) where size(url) <= 4 * 1024 * 1024 {
        codeLines(try Data(contentsOf: url), &out)
      }
    }
    return out
  }

  private static func size(_ url: URL) -> Int {
    ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue ?? 0
  }

  private static func codeLines(_ code: Data, _ out: inout [String]) {
    // The word first: it is quicker than the pattern.
    for line in lines(code) {
      if out.count >= 60 { return }
      guard line.range(of: "version", options: .caseInsensitive) != nil else { continue }
      let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
      if text.utf16.count <= 160, matches(codePattern, text) { out.append(text) }
    }
  }

  static func texts(_ game: URL) throws -> [String] {
    let names = try FileManager.default.contentsOfDirectory(atPath: game.path)
      .filter { name in
        var isDir: ObjCBool = false
        let url = game.appendingPathComponent(name)
        return isPaper(name) && FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && !isDir.boolValue && size(url) <= maxPaper
      }
      .sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
    return try names.prefix(maxPapers).flatMap { paperLines($0, try Data(contentsOf: game.appendingPathComponent($0))) }
  }

  /// The lines with a version among the first 60 of a readme or a changelog.
  static func paperLines(_ name: String, _ data: Data) -> [String] {
    var out: [String] = []
    for raw in lines(data).prefix(60) where out.count < 12 {
      let line = raw.replacingOccurrences(of: "\u{FEFF}", with: "").replacingOccurrences(of: "\t", with: " ")
        .trimmingCharacters(in: .whitespacesAndNewlines)
      if line.utf16.count <= 160, matches(numberPattern, line) { out.append("\(name)\t\(line)") }
    }
    return out
  }

  /// Numbers such as "4.1.1" that end a text of a GBA game of this series,
  /// after "v" or "Version": "Continue v4.1.1". Its letters are not ASCII:
  /// 0xA1 is "0", 0xAD the dot, 0xFF ends a text.
  static func rom(_ url: URL) throws -> [String] {
    let data = try Data(contentsOf: url, options: .alwaysMapped)
    var out = Set<String>()
    data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
      let b = raw.bindMemory(to: UInt8.self)
      guard b.count > 32 else { return }
      for i in 32..<b.count where b[i] == 0xFF && digit(b[i - 1]) {
        if let v = ending(b, i) { out.insert(v) }
      }
    }
    return Array(out.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }.prefix(20))
  }

  private static func digit(_ c: UInt8) -> Bool { c >= 0xA1 && c <= 0xAA }
  private static func letterV(_ c: UInt8) -> Bool { c == 0xEA || c == 0xD0 }
  private static let ersion: [UInt8] = [0xD9, 0xE6, 0xE7, 0xDD, 0xE3, 0xE2, 0x00]

  private static func ending(_ b: UnsafeBufferPointer<UInt8>, _ end: Int) -> String? {
    var at = end, dots = 0, digits = 0
    var text: [UInt8] = []
    while at > end - 16, digit(b[at - 1]) || (b[at - 1] == 0xAD && digits > 0) {
      at -= 1
      if b[at] == 0xAD {
        dots += 1
        digits = 0
        text.append(UInt8(ascii: "."))
      } else {
        digits += 1
        text.append(UInt8(ascii: "0") + b[at] - 0xA1)
      }
      if digits > 2 { return nil }
    }
    guard digits > 0, (1...3).contains(dots) else { return nil }
    // "v" or "V" with a space or a new text before it, or "Version ".
    let v = letterV(b[at - 1]) && (b[at - 2] == 0x00 || b[at - 2] == 0xFF || b[at - 2] == 0xFE)
    let word = letterV(b[at - 8]) && ersion.indices.allSatisfy { b[at - 7 + $0] == ersion[$0] }
    return v || word ? String(decoding: text.reversed(), as: UTF8.self) : nil
  }
}
