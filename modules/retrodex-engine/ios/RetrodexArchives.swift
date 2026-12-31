import ExpoModulesCore
import Foundation
import ZIPFoundation

// Archives the zip reader (ZIPFoundation) cannot open: .rar (RAR4/RAR5),
// .7z, zips whose entries use LZMA, XZ or BZip2, and installers (.exe) made
// with Inno Setup, never run. They are read with
// libarchive (rdxtools.xcframework) and rewritten once as a plain zip in the
// cache, so the rest of the import reads them like any other zip — the same
// approach as Android (prepareZip there).
enum RetrodexArchives {
  enum Kind { case rar, sevenZip, oddZip, program }

  static func kind(_ url: URL) -> Kind? {
    let h = [UInt8](RetrodexHandheld.head(url, 4096))
    if h.count >= 6 && h[0] == 0x52 && h[1] == 0x61 && h[2] == 0x72 && h[3] == 0x21 && h[4] == 0x1A && h[5] == 0x07 {
      return .rar
    }
    if h.count >= 6 && h[0] == 0x37 && h[1] == 0x7A && h[2] == 0xBC && h[3] == 0xAF && h[4] == 0x27 && h[5] == 0x1C {
      return .sevenZip
    }
    if h.count >= 2 && h[0] == 0x50 && h[1] == 0x4B, let methods = zipMethods(url), !methods.isSubset(of: [0, 8]) {
      return .oddZip
    }
    // "MZ", and "PE" where the header says: a Windows program.
    if h.count >= 64 && h[0] == 0x4D && h[1] == 0x5A {
      let at = Int(h[60]) | Int(h[61]) << 8 | Int(h[62]) << 16 | Int(h[63]) << 24
      if at + 4 <= h.count && Array(h[at..<at + 4]) == [0x50, 0x45, 0, 0] { return .program }
    }
    return nil
  }

  /// Compression methods used by the entries of a zip, read from its
  /// central directory; nil when the index cannot be read.
  static func zipMethods(_ url: URL) -> Set<UInt16>? {
    guard let f = try? FileHandle(forReadingFrom: url) else { return nil }
    defer { try? f.close() }
    guard let size = try? f.seekToEnd(), size >= 22 else { return nil }
    let tailLen = min(size, 65_557)
    guard (try? f.seek(toOffset: size - tailLen)) != nil, let tailData = try? f.read(upToCount: Int(tailLen)) else { return nil }
    let tail = [UInt8](tailData)
    func le16(_ b: [UInt8], _ i: Int) -> UInt64 { UInt64(b[i]) | UInt64(b[i + 1]) << 8 }
    func le32(_ b: [UInt8], _ i: Int) -> UInt64 { le16(b, i) | le16(b, i + 2) << 16 }
    func le64(_ b: [UInt8], _ i: Int) -> UInt64 { le32(b, i) | le32(b, i + 4) << 32 }
    var eocd = -1
    var i = tail.count - 22
    while i >= 0 {
      if tail[i] == 0x50 && tail[i + 1] == 0x4B && tail[i + 2] == 5 && tail[i + 3] == 6 { eocd = i; break }
      i -= 1
    }
    guard eocd >= 0 else { return nil }
    var count = le16(tail, eocd + 10)
    var cdSize = le32(tail, eocd + 12)
    var cdOffset = le32(tail, eocd + 16)
    // Zip64: the real values are in the zip64 end record.
    if (cdOffset == 0xFFFF_FFFF || count == 0xFFFF || cdSize == 0xFFFF_FFFF), eocd >= 20,
       tail[eocd - 20] == 0x50, tail[eocd - 19] == 0x4B, tail[eocd - 18] == 6, tail[eocd - 17] == 7 {
      let recOffset = le64(tail, eocd - 20 + 8)
      guard (try? f.seek(toOffset: recOffset)) != nil, let rec = try? f.read(upToCount: 56), rec.count == 56 else { return nil }
      let r = [UInt8](rec)
      count = le64(r, 32)
      cdSize = le64(r, 40)
      cdOffset = le64(r, 48)
    }
    guard cdSize < 256 * 1024 * 1024, (try? f.seek(toOffset: cdOffset)) != nil,
          let cdData = try? f.read(upToCount: Int(cdSize)) else { return nil }
    let cd = [UInt8](cdData)
    var methods = Set<UInt16>()
    var p = 0
    var n: UInt64 = 0
    while n < count && p + 46 <= cd.count && cd[p] == 0x50 && cd[p + 1] == 0x4B && cd[p + 2] == 1 && cd[p + 3] == 2 {
      methods.insert(UInt16(le16(cd, p + 10)))
      p += 46 + Int(le16(cd, p + 28)) + Int(le16(cd, p + 30)) + Int(le16(cd, p + 32))
      n += 1
    }
    return methods
  }

  /// A plain zip copy of [url] when it needs one (see above); nil otherwise.
  static func convertIfNeeded(_ url: URL, progress: @escaping (Int64, Int64) -> Void) throws -> URL? {
    guard let kind = kind(url) else { return nil }
    if kind == .oddZip, let methods = zipMethods(url), methods.contains(9) {
      // Deflate64 (zips made by Windows for very big files): not in libarchive.
      throw Exception(name: "ERR_ZIP_UNSUPPORTED", description: "Deflate64 zip", code: "ERR_ZIP_UNSUPPORTED")
    }
    let fd = open(url.path, O_RDONLY)
    guard fd >= 0 else {
      throw Exception(name: "ERR_ZIP_INCOMPLETE", description: "Cannot open the archive", code: "ERR_ZIP_INCOMPLETE")
    }
    defer { close(fd) }
    guard let reader = kind == .oddZip ? rdx_open_fd_zip(fd) : rdx_open_fd(fd) else {
      throw Exception(name: "ERR_ZIP_INCOMPLETE", description: "Cannot open the archive", code: "ERR_ZIP_INCOMPLETE")
    }
    defer { rdx_close(reader) }
    let total = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
    let out = RetrodexImport.newCacheFile()
    let fm = FileManager.default
    do {
      let zip: Archive
      do {
        zip = try Archive(url: out, accessMode: .create)
      } catch {
        throw Exception(name: "ERR_ZIP_INCOMPLETE", description: "Cannot write the cache: \(error)", code: "ERR_ZIP_INCOMPLETE")
      }
      var done: Int64 = 0
      while true {
        var namePtr: UnsafePointer<CChar>? = nil
        var size: Int64 = 0
        var isDir: Int32 = 0
        var encrypted: Int32 = 0
        let r = rdx_next(reader, &namePtr, &size, &isDir, &encrypted)
        if r == 0 { break }
        if r < 0 { throw readError(reader) }
        guard let namePtr else { continue }
        let name = String(cString: namePtr).replacingOccurrences(of: "\\", with: "/")
        if encrypted != 0 {
          throw Exception(name: "ERR_ZIP_PASSWORD", description: "The archive has a password", code: "ERR_ZIP_PASSWORD")
        }
        if name.isEmpty || name.hasPrefix("/") || name.split(separator: "/").contains("..") { continue }
        if isDir != 0 {
          try zip.addEntry(with: name.hasSuffix("/") ? name : name + "/", type: .directory, uncompressedSize: Int64(0),
                           provider: { _, _ in Data() })
          continue
        }
        var failure: Error? = nil
        let length = max(size, 0)
        try zip.addEntry(with: name, type: .file, uncompressedSize: length, compressionMethod: .none,
                         bufferSize: 1 << 20, provider: { _, chunk in
          var data = Data(count: chunk)
          var filled = 0
          while filled < chunk {
            let n = data.withUnsafeMutableBytes { raw in
              rdx_read(reader, raw.baseAddress!.advanced(by: filled), chunk - filled)
            }
            if n <= 0 {
              failure = readError(reader)
              throw failure!
            }
            filled += Int(n)
          }
          return data
        })
        if let failure { throw failure }
        done += length
        progress(done, max(total, done))
      }
    } catch {
      try? fm.removeItem(at: out)
      throw error
    }
    return out
  }

  private static func readError(_ reader: OpaquePointer) -> Error {
    let message = rdx_error(reader).map { String(cString: $0) } ?? "Cannot read the archive"
    if message.hasPrefix("installer:") {
      return Exception(name: "ERR_INSTALLER", description: message, code: "ERR_INSTALLER")
    }
    let lower = message.lowercased()
    if lower.contains("passphrase") || lower.contains("encrypt") || lower.contains("password") {
      return Exception(name: "ERR_ZIP_PASSWORD", description: message, code: "ERR_ZIP_PASSWORD")
    }
    if lower.contains("unsupported") || lower.contains("not supported") {
      return Exception(name: "ERR_ZIP_UNSUPPORTED", description: message, code: "ERR_ZIP_UNSUPPORTED")
    }
    return Exception(name: "ERR_ZIP_INCOMPLETE", description: message, code: "ERR_ZIP_INCOMPLETE")
  }
}
