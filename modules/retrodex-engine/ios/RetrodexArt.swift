import ExpoModulesCore
import Foundation
import PhotosUI
import UIKit
import UniformTypeIdentifiers

// Cover art for the Library on iPhone: the same files as the Android module
// (art/<folder, see RetrodexSaveFolders>/<kind>-<time>.<ext> + art.json with the credits).
enum RetrodexArt {
  static let kinds = ["custom", "hero", "grid"]

  static func dir(_ game: URL) -> URL {
    RetrodexPaths.support.appendingPathComponent("art", isDirectory: true)
      // Only pictures: without a folder of its own the Library must open anyway.
      .appendingPathComponent((try? RetrodexPaths.saveFolders.of(game)) ?? game.lastPathComponent, isDirectory: true)
  }

  /// Newest art file of a kind.
  static func file(_ game: URL, _ kind: String) -> URL? {
    let files = (try? FileManager.default.contentsOfDirectory(at: dir(game), includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
    return files
      .filter { $0.lastPathComponent.hasPrefix("\(kind)-") && $0.pathExtension != "part" }
      .max { a, b in
        let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        return da < db
      }
  }

  static func info(_ game: URL) -> [String: Any] {
    guard let data = try? Data(contentsOf: dir(game).appendingPathComponent("art.json")),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
    return json
  }

  /// Fields for listGames: <kind>Art paths and the credits.
  static func listFields(_ game: URL) -> [String: String] {
    var out: [String: String] = [:]
    for k in kinds { if let f = file(game, k) { out["\(k)Art"] = f.path } }
    let i = info(game)
    for k in ["heroCredit", "gridCredit"] { if let v = i[k] as? String, !v.isEmpty { out[k] = v } }
    return out
  }

  /// Replaces the art of one kind (fresh file name, so image caches refresh).
  static func store(_ game: URL, kind: String, ext: String, credit: String?, data: Data) throws -> String {
    guard !data.isEmpty else { throw Exception(name: "ERR_COVER", description: "Empty image", code: "ERR_COVER") }
    let fm = FileManager.default
    let d = dir(game)
    try fm.createDirectory(at: d, withIntermediateDirectories: true)
    let safe = ["png", "jpg", "jpeg", "webp", "gif", "heic"].contains(ext.lowercased()) ? ext.lowercased() : "png"
    let name = "\(kind)-\(Int(Date().timeIntervalSince1970 * 1000)).\(safe)"
    let dest = d.appendingPathComponent(name)
    try data.write(to: dest, options: .atomic)
    for f in (try? fm.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []
    where f.lastPathComponent.hasPrefix("\(kind)-") && f.lastPathComponent != name {
      try? fm.removeItem(at: f)
    }
    var i = info(game)
    if let credit, !credit.isEmpty { i["\(kind)Credit"] = credit } else { i.removeValue(forKey: "\(kind)Credit") }
    if let json = try? JSONSerialization.data(withJSONObject: i) {
      try? json.write(to: d.appendingPathComponent("art.json"), options: .atomic)
    }
    return dest.path
  }

  static func checkGame(_ gamePath: String) throws -> URL {
    let game = URL(fileURLWithPath: gamePath)
    // GBA and DS games too: without this none of them ever took a cover on iPhone.
    guard RetrodexHandheld.isGameDir(game) else {
      throw Exception(name: "ERR_NO_GAME", description: "Game.ini not found in \(gamePath)", code: "ERR_NO_GAME")
    }
    return game
  }

  static func download(gamePath: String, kind: String, url: String, credit: String?) async throws -> String? {
    guard kind == "hero" || kind == "grid" else {
      throw Exception(name: "ERR_COVER", description: "Unknown art kind: \(kind)", code: "ERR_COVER")
    }
    guard url.hasPrefix("https://"), let u = URL(string: url) else {
      throw Exception(name: "ERR_COVER", description: "Only https images", code: "ERR_COVER")
    }
    let game = try checkGame(gamePath)
    var request = URLRequest(url: u, timeoutInterval: 30)
    request.setValue("Retrodex", forHTTPHeaderField: "User-Agent")
    let (data, response) = try await URLSession.shared.data(for: request)
    if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
      throw Exception(name: "ERR_COVER", description: "HTTP \(http.statusCode)", code: "ERR_COVER")
    }
    let ext = (u.path as NSString).pathExtension.isEmpty ? "png" : (u.path as NSString).pathExtension
    return try store(game, kind: kind, ext: ext, credit: credit, data: data)
  }

  static func clear(gamePath: String, kind: String) {
    let d = dir(URL(fileURLWithPath: gamePath))
    if kind == "all" {
      try? FileManager.default.removeItem(at: d)
      return
    }
    for f in (try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []
    where f.lastPathComponent.hasPrefix("\(kind)-") {
      try? FileManager.default.removeItem(at: f)
    }
  }
}

/// Photo picker for a custom cover (no photo library permission needed).
final class RetrodexCoverPicker: NSObject, PHPickerViewControllerDelegate {
  static var current: RetrodexCoverPicker?
  private let promise: Promise
  private let game: URL

  private init(promise: Promise, game: URL) {
    self.promise = promise
    self.game = game
  }

  static func present(gamePath: String, from vc: UIViewController?, promise: Promise) {
    guard let vc else {
      promise.reject("ERR_NO_SCREEN", "No screen to show the picker")
      return
    }
    let game: URL
    do { game = try RetrodexArt.checkGame(gamePath) } catch {
      promise.reject("ERR_NO_GAME", "Game.ini not found in \(gamePath)")
      return
    }
    var config = PHPickerConfiguration()
    config.filter = .images
    config.selectionLimit = 1
    let picker = PHPickerViewController(configuration: config)
    let delegate = RetrodexCoverPicker(promise: promise, game: game)
    current = delegate
    picker.delegate = delegate
    RetrodexPickers.show(picker, over: vc) {
      guard current === delegate else { return }
      current = nil
      promise.reject("ERR_NO_SCREEN", "The picker did not open")
    }
  }

  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true)
    guard let provider = results.first?.itemProvider else {
      promise.resolve(nil)
      RetrodexCoverPicker.current = nil
      return
    }
    // PNG/JPEG as they are; anything else (HEIC…) converted to JPEG.
    provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, error in
      defer { RetrodexCoverPicker.current = nil }
      guard let data, let image = UIImage(data: data) else {
        self.promise.reject("ERR_COVER", "Could not read the picture: \(error?.localizedDescription ?? "unknown")")
        return
      }
      let isPng = data.starts(with: [0x89, 0x50, 0x4E, 0x47])
      let isJpeg = data.starts(with: [0xFF, 0xD8])
      let bytes = (isPng || isJpeg) ? data : (image.jpegData(compressionQuality: 0.9) ?? data)
      do {
        let path = try RetrodexArt.store(self.game, kind: "custom", ext: isPng ? "png" : "jpg", credit: nil, data: bytes)
        self.promise.resolve(path)
      } catch {
        self.promise.reject("ERR_COVER", "Could not save the picture: \(error.localizedDescription)")
      }
    }
  }
}
