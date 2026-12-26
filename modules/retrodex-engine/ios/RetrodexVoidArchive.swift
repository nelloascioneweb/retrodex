import Compression
import CryptoKit
import Foundation

/// Pokémon Void packs its files in an encrypted archive of its own ("VOIDPAK1"),
/// which only its Game.exe reads. Its developers let Retrodex open it: the files
/// are taken out once, next to Game.ini, and the archive is removed.
///
/// The key is not here: it is found in the Game.exe of the player's own copy,
/// and the archive's header says when it is the right one. Same code as
/// VoidArchive.java and desktop/src/void-archive.ts, tested with the same
/// invented archive (test/void).
enum RetrodexVoidArchive {
  /// ERR_ARCHIVE_KEY, ERR_ARCHIVE_DAMAGED or ERR_NO_SPACE.
  struct Stop: Error {
    let code: String
    let message: String
  }

  private static let head = 0x50
  private static let room: Int64 = 50 * 1024 * 1024
  private static let most: UInt64 = 1 << 30

  private struct Entry {
    let name: String
    let offset: UInt64
    let stored: Int
    let size: Int
    let crc: UInt32
    let packed: Bool
    let ordinal: [UInt8]
  }

  /// A folder of the game, with the files it had before, whatever their letter case.
  private struct Folder {
    let dir: URL
    var before: [String: String] = [:]

    init(_ dir: URL) {
      self.dir = dir
      for n in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] { before[n.lowercased()] = n }
    }

    func at(_ name: String) -> URL { dir.appendingPathComponent(before[name.lowercased()] ?? name) }
  }

  /// True when the game has an archive of this kind.
  static func isThere(_ game: URL) -> Bool {
    guard let name = Folder(game).before["game.rgssad"],
          let input = try? FileHandle(forReadingFrom: game.appendingPathComponent(name)) else { return false }
    defer { try? input.close() }
    return (try? input.read(upToCount: 8)) == Data("VOIDPAK1".utf8)
  }

  /// False when the game has no such archive. It goes only at the end: after
  /// an interruption it is done again from the start.
  static func unpack(_ game: URL, progress: (Int64, Int64) -> Void) throws -> Bool {
    let top = Folder(game)
    guard let name = top.before["game.rgssad"] else { return false }
    let file = game.appendingPathComponent(name)
    let input = try FileHandle(forReadingFrom: file)
    defer { try? input.close() }
    let end = try input.seekToEnd()
    guard end >= UInt64(head) else { return false }
    let header = try take(input, 0, head)
    guard header.starts(with: Array("VOIDPAK1".utf8)) else { return false }
    let salt = Array(header[8..<24])
    guard let exe = top.before["game.exe"] else { throw noKey("Game.exe is missing") }
    let key = try findKey([UInt8](Data(contentsOf: game.appendingPathComponent(exe), options: .mappedIfSafe)), header)
    let dataKey = hmac(key, salt, text("VOID_DATA_KEY"))
    let entries = try index(input, end, header, hmac(key, salt, text("VOID_TABLE_KEY")))
    let total = entries.reduce(Int64(0)) { $0 + Int64($1.size) }
    if let free = freeSpace(game), free < total + room {
      throw Stop(code: "ERR_NO_SPACE", message: "Not enough space: \(total + room) bytes needed")
    }
    var folders = ["": top]
    var done: Int64 = 0, said: Int64 = 0
    for e in entries {
      try autoreleasepool {
        var data = try take(input, e.offset, e.stored)
        chacha(dataKey, hmac(dataKey, text("FILE_NONCE:"), e.ordinal), &data)
        if e.packed {
          guard let open = inflate(data, e.size) else { throw damaged(e.name) }
          data = open
        }
        guard data.count == e.size, crc32(data) == e.crc else { throw damaged(e.name) }
        let parts = e.name.split(separator: "/").map(String.init)
        try Data(data).write(to: folder(&folders, Array(parts.dropLast())).at(parts[parts.count - 1]))
      }
      done += Int64(e.size)
      if done - said > 4 * 1024 * 1024 {
        said = done
        progress(done, total)
      }
    }
    progress(total, total)
    try FileManager.default.removeItem(at: file)
    return true
  }

  private static func folder(_ known: inout [String: Folder], _ parts: [String]) throws -> Folder {
    let id = parts.joined(separator: "/").lowercased()
    if let f = known[id] { return f }
    let dir = try folder(&known, Array(parts.dropLast())).at(parts[parts.count - 1])
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let f = Folder(dir)
    known[id] = f
    return f
  }

  private static func freeSpace(_ game: URL) -> Int64? {
    let v = try? game.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
    // The first is 0 where the system does not know it.
    if let n = v?.volumeAvailableCapacityForImportantUsage, n > 0 { return n }
    return v?.volumeAvailableCapacity.map(Int64.init)
  }

  private static func take(_ input: FileHandle, _ from: UInt64, _ length: Int) throws -> [UInt8] {
    guard length > 0 else { return [] }
    try input.seek(toOffset: from)
    let data = try input.read(upToCount: length) ?? Data()
    guard data.count == length else { throw damaged("it ends early") }
    return [UInt8](data)
  }

  private static func index(_ input: FileHandle, _ end: UInt64, _ header: [UInt8], _ key: [UInt8]) throws -> [Entry] {
    let count = u64(header, 0x18), from = u64(header, 0x20), length = u64(header, 0x28)
    guard from >= UInt64(head), length > 0, length <= 64 << 20, from <= end, length <= end - from else { throw damaged("index") }
    var packed = try take(input, from, Int(length))
    chacha(key, hmac(key, text("TABLE_NONCE")), &packed)
    // Its size is not written anywhere.
    var room = max(1 << 16, packed.count * 4)
    var open = inflate(packed, room)
    while let t = open, t.count == room, room < 256 << 20 {
      room *= 4
      open = inflate(packed, room)
    }
    guard let t = open else { throw damaged("index") }
    var out: [Entry] = []
    var p = 0
    while p < t.count {
      guard p + 2 <= t.count else { throw damaged("index") }
      let n = Int(t[p]) | Int(t[p + 1]) << 8
      p += 2
      guard p + n + 37 <= t.count else { throw damaged("index") }
      let name = String(decoding: t[p..<(p + n)], as: UTF8.self)
      p += n
      let offset = u64(t, p), stored = u64(t, p + 8), size = u64(t, p + 16)
      guard safe(name), offset >= UInt64(head), offset <= end, stored <= end - offset, stored <= most, size <= most else { throw damaged(name) }
      out.append(Entry(name: name, offset: offset, stored: Int(stored), size: Int(size), crc: u32(t, p + 24), packed: t[p + 28] == 1,
                       ordinal: Array(t[(p + 29)..<(p + 37)])))
      p += 37
    }
    guard UInt64(out.count) == count else { throw damaged("index") }
    return out
  }

  /// Only paths inside the game's folder, and never the files Retrodex reads there.
  private static func safe(_ name: String) -> Bool {
    if name.utf8.contains(where: { $0 == 0x5C || $0 == 0x3A || $0 == 0 }) { return false }
    for part in name.split(separator: "/", omittingEmptySubsequences: false) where part.isEmpty || part == "." || part == ".." { return false }
    return !["game.rgssad", "retrodex.json"].contains(name.lowercased())
  }

  /// The 32 bytes of the game's program that give the check in the archive's header.
  private static func findKey(_ b: [UInt8], _ header: [UInt8]) throws -> [UInt8] {
    let salt = Array(header[8..<24]), numbers = Array(header[0x18..<0x30]), want = Array(header[0x30..<head])
    guard b.count > 0x40 else { throw noKey("Game.exe is not a Windows program") }
    let start = Int(u32(b, 0x3C))
    guard start + 24 <= b.count else { throw noKey("Game.exe is not a Windows program") }
    let count = Int(b[start + 6]) | Int(b[start + 7]) << 8
    let table = start + 24 + (Int(b[start + 20]) | Int(b[start + 21]) << 8)
    guard table + count * 40 <= b.count else { throw noKey("Game.exe is not a Windows program") }
    let sections = (0..<count).map { i -> (name: String, from: Int, to: Int) in
      let s = table + i * 40, from = Int(u32(b, s + 20))
      return (String(decoding: b[s..<(s + 8)].prefix { $0 != 0 }, as: UTF8.self), from,
              min(b.count, from + Int(min(u32(b, s + 8), u32(b, s + 16)))))
    }
    for step in [16, 8, 4] {
      for name in [".rodata", ".rdata", ".data"] {
        for s in sections where s.name == name {
          var a = s.from - step
          while a + step + 32 <= s.to {
            a += step
            // Tried in the round before.
            if step < 16 && (a - s.from) % (step * 2) == 0 { continue }
            var zeros = 0
            for i in 0..<32 where b[a + i] == 0 { zeros += 1 }
            if zeros > 4 { continue }
            let key = Array(b[a..<(a + 32)])
            if hmac(hmac(key, salt, text("VOID_AUTH_KEY")), salt, numbers) == want { return key }
          }
        }
      }
    }
    throw noKey("The key is not in Game.exe")
  }

  private static func damaged(_ what: String) -> Stop { Stop(code: "ERR_ARCHIVE_DAMAGED", message: "Damaged archive: \(what)") }
  private static func noKey(_ why: String) -> Stop { Stop(code: "ERR_ARCHIVE_KEY", message: why) }
  private static func text(_ s: String) -> [UInt8] { Array(s.utf8) }

  private static func u32(_ b: [UInt8], _ at: Int) -> UInt32 {
    UInt32(b[at]) | UInt32(b[at + 1]) << 8 | UInt32(b[at + 2]) << 16 | UInt32(b[at + 3]) << 24
  }

  private static func u64(_ b: [UInt8], _ at: Int) -> UInt64 { UInt64(u32(b, at)) | UInt64(u32(b, at + 4)) << 32 }

  private static func hmac(_ key: [UInt8], _ parts: [UInt8]...) -> [UInt8] {
    var h = HMAC<SHA256>(key: SymmetricKey(data: key))
    for p in parts { h.update(data: p) }
    return Array(h.finalize())
  }

  /// At most `size` bytes; nil when the data is not good.
  private static func inflate(_ x: [UInt8], _ size: Int) -> [UInt8]? {
    guard x.count > 2 else { return nil }
    if size == 0 { return [] }
    // COMPRESSION_ZLIB is the bare data, without zlib's two bytes in front.
    let out = [UInt8](unsafeUninitializedCapacity: size) { to, count in
      count = x.withUnsafeBufferPointer { from in
        compression_decode_buffer(to.baseAddress!, size, from.baseAddress! + 2, from.count - 2, nil, COMPRESSION_ZLIB)
      }
    }
    return out.isEmpty ? nil : out
  }

  private static let crcTable: [UInt32] = (0..<256).map { n in
    (0..<8).reduce(UInt32(n)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
  }

  private static func crc32(_ data: [UInt8]) -> UInt32 {
    var c: UInt32 = 0xFFFF_FFFF
    crcTable.withUnsafeBufferPointer { t in
      data.withUnsafeBufferPointer { d in
        for b in d { c = t[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
      }
    }
    return ~c
  }

  /// The original ChaCha20, in place: a 64-bit block counter that starts from the first 8 bytes of `iv`.
  private static func chacha(_ key: [UInt8], _ iv: [UInt8], _ data: inout [UInt8]) {
    var s: [UInt32] = [0x6170_7865, 0x3320_646E, 0x7962_2D32, 0x6B20_6574]
    for i in 0..<8 { s.append(u32(key, i * 4)) }
    for i in 0..<4 { s.append(u32(iv, i * 4)) }
    var out = [UInt32](repeating: 0, count: 16)
    let length = data.count
    data.withUnsafeMutableBytes { d in
      s.withUnsafeMutableBufferPointer { s in
        out.withUnsafeMutableBufferPointer { x in
          var p = 0
          while p < length {
            block(s, x)
            if p + 64 <= length {
              for i in 0..<16 {
                let at = p + i * 4
                d.storeBytes(of: d.loadUnaligned(fromByteOffset: at, as: UInt32.self) ^ x[i].littleEndian, toByteOffset: at, as: UInt32.self)
              }
            } else {
              for i in 0..<(length - p) { d[p + i] ^= UInt8(truncatingIfNeeded: x[i >> 2] >> UInt32((i & 3) * 8)) }
            }
            s[12] &+= 1
            if s[12] == 0 { s[13] &+= 1 }
            p += 64
          }
        }
      }
    }
  }

  @inline(__always)
  private static func quarter(_ a: inout UInt32, _ b: inout UInt32, _ c: inout UInt32, _ d: inout UInt32) {
    a &+= b; d ^= a; d = d << 16 | d >> 16
    c &+= d; b ^= c; b = b << 12 | b >> 20
    a &+= b; d ^= a; d = d << 8 | d >> 24
    c &+= d; b ^= c; b = b << 7 | b >> 25
  }

  private static func block(_ s: UnsafeMutableBufferPointer<UInt32>, _ x: UnsafeMutableBufferPointer<UInt32>) {
    var a = s[0], b = s[1], c = s[2], d = s[3], e = s[4], f = s[5], g = s[6], h = s[7]
    var i = s[8], j = s[9], k = s[10], l = s[11], m = s[12], n = s[13], o = s[14], q = s[15]
    for _ in 0..<10 {
      quarter(&a, &e, &i, &m); quarter(&b, &f, &j, &n); quarter(&c, &g, &k, &o); quarter(&d, &h, &l, &q)
      quarter(&a, &f, &k, &q); quarter(&b, &g, &l, &m); quarter(&c, &h, &i, &n); quarter(&d, &e, &j, &o)
    }
    x[0] = a &+ s[0]; x[1] = b &+ s[1]; x[2] = c &+ s[2]; x[3] = d &+ s[3]
    x[4] = e &+ s[4]; x[5] = f &+ s[5]; x[6] = g &+ s[6]; x[7] = h &+ s[7]
    x[8] = i &+ s[8]; x[9] = j &+ s[9]; x[10] = k &+ s[10]; x[11] = l &+ s[11]
    x[12] = m &+ s[12]; x[13] = n &+ s[13]; x[14] = o &+ s[14]; x[15] = q &+ s[15]
  }
}
