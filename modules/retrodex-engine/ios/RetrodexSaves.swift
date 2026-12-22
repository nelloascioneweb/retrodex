import ExpoModulesCore
import Foundation
import UIKit
import UniformTypeIdentifiers

// Export and import of the player's saves on iPhone: the same rules as the
// Android SaveTransfer.java, with the iOS file picker.
enum RetrodexSaves {
  static let extensions = [".rxdata", ".rvdata", ".rvdata2"]
  /// Saves written within a minute of the import are the game's own.
  static let importMargin: TimeInterval = 60

  static func isSaveFileName(_ name: String) -> Bool {
    let lower = name.lowercased()
    return extensions.contains { lower.hasSuffix($0) }
  }

  /// Save files under [dir] (not in Data/, where games keep their own data),
  /// first one found per name.
  static func collect(_ dir: URL, into out: inout [String: URL], order: inout [String]) {
    let fm = FileManager.default
    let children = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
    for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
      let isDir = (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
      if isDir {
        if child.lastPathComponent.lowercased() == "data" { continue }
        collect(child, into: &out, order: &order)
      } else if isSaveFileName(child.lastPathComponent), out[child.lastPathComponent] == nil {
        out[child.lastPathComponent] = child
        order.append(child.lastPathComponent)
      }
    }
  }

  static func installedAt(_ game: URL) -> Date? {
    let meta = RetrodexImport.readMeta(game)
    let ms = max((meta["importedAt"] as? Double) ?? 0, (meta["patchedAt"] as? Double) ?? 0)
    return ms > 0 ? Date(timeIntervalSince1970: ms / 1000) : nil
  }

  /// The player's saves: everything in the save folder, plus save files in
  /// the game folder written after the import (games that save next to Game.ini).
  static func findUserSaves(_ game: URL) -> [URL] {
    var found: [String: URL] = [:]
    var order: [String] = []
    collect(RetrodexPaths.saveDir(for: game), into: &found, order: &order)
    var inGame: [String: URL] = [:]
    var inGameOrder: [String] = []
    collect(game, into: &inGame, order: &inGameOrder)
    let since = installedAt(game)
    func modified(_ url: URL) -> Date {
      (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }
    for name in inGameOrder {
      let url = inGame[name]!
      if let since, modified(url) <= since.addingTimeInterval(importMargin) { continue }
      // The same name in both places (saves imported once, then played in a
      // game that writes next to Game.ini): the last one written is the player's.
      if let other = found[name] {
        if modified(url) > modified(other) { found[name] = url }
      } else {
        found[name] = url
        order.append(name)
      }
    }
    return order.compactMap { found[$0] }
  }

  /// Copies picked files into the save folder (and into the game folder when
  /// the game keeps its saves there). Not save files are skipped.
  static func importFiles(_ urls: [URL], game: URL) -> [String: [String]] {
    let fm = FileManager.default
    let saveDir = RetrodexPaths.saveDir(for: game)
    var existing: [String: URL] = [:]
    var order: [String] = []
    collect(saveDir, into: &existing, order: &order)
    let gameFolderSaves = existing.isEmpty || existing.keys.contains { fm.fileExists(atPath: game.appendingPathComponent($0).path) }
    var imported: [String] = []
    var skipped: [String] = []
    // Without a copy of the saves about to be replaced, nothing is replaced.
    guard (try? RetrodexEngineModule.cloudSaves(game.path).snapshot()) != nil else {
      return ["imported": [], "skipped": urls.map(\.lastPathComponent)]
    }
    for url in urls {
      let name = url.lastPathComponent
      guard isSaveFileName(name) else { skipped.append(name); continue }
      do {
        let data = try Data(contentsOf: url)
        if data.isEmpty { throw cloudError("Empty file") }
        try data.write(to: saveDir.appendingPathComponent(name), options: .atomic)
        let inGame = game.appendingPathComponent(name)
        if fm.fileExists(atPath: inGame.path) || gameFolderSaves {
          try data.write(to: inGame, options: .atomic)
        }
        imported.append(name)
      } catch {
        skipped.append(name)
      }
    }
    return ["imported": imported, "skipped": skipped]
  }
}

/// File pickers for the saves: export (the user picks where to put copies)
/// and import (the user picks save files).
final class RetrodexSavesPicker: NSObject, UIDocumentPickerDelegate {
  static var current: RetrodexSavesPicker?
  /// Where the result goes: a JS promise, or the in-game menu.
  struct Reply {
    let resolve: (Any?) -> Void
    let reject: (String, String) -> Void
    init(_ promise: Promise) {
      resolve = { promise.resolve($0) }
      reject = { promise.reject($0, $1) }
    }
    init(resolve: @escaping (Any?) -> Void, reject: @escaping (String, String) -> Void) {
      self.resolve = resolve
      self.reject = reject
    }
  }
  private let promise: Reply
  private let game: URL
  private let exporting: [String]?
  private let tempDir: URL?

  private init(promise: Reply, game: URL, exporting: [String]?, tempDir: URL?) {
    self.promise = promise
    self.game = game
    self.exporting = exporting
    self.tempDir = tempDir
  }

  static func present(export: Bool, gamePath: String, from vc: UIViewController?, promise: Promise) {
    present(export: export, gamePath: gamePath, from: vc, reply: Reply(promise))
  }

  static func present(export: Bool, gamePath: String, from vc: UIViewController?, reply promise: Reply) {
    guard let vc else {
      promise.reject("ERR_NO_SCREEN", "No screen to show the file picker")
      return
    }
    let game = URL(fileURLWithPath: gamePath)
    guard RetrodexHandheld.isGameDir(game) else {
      promise.reject("ERR_NO_GAME", "Game.ini not found in \(gamePath)")
      return
    }
    let handheld = RetrodexHandheld.isHandheldGame(game)
    let picker: UIDocumentPickerViewController
    let delegate: RetrodexSavesPicker
    if export {
      // A GBA/DS game has one cartridge save, exported as "<title>.sav".
      let saves: [(URL, String)] = handheld
        ? RetrodexHandheld.cartridgeSave(game).map { [($0, RetrodexHandheld.exportName(game))] } ?? []
        : RetrodexSaves.findUserSaves(game).map { ($0, $0.lastPathComponent) }
      if saves.isEmpty {
        promise.resolve(["exported": [String]()])
        return
      }
      // Copies with the plain names, in one folder, for the system exporter.
      let temp = FileManager.default.temporaryDirectory.appendingPathComponent("saves-" + UUID().uuidString, isDirectory: true)
      do {
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        for (s, name) in saves { try FileManager.default.copyItem(at: s, to: temp.appendingPathComponent(name)) }
      } catch {
        promise.reject("ERR_SAVES", "Cannot prepare the saves: \(error.localizedDescription)")
        return
      }
      let urls = saves.map { temp.appendingPathComponent($0.1) }
      picker = UIDocumentPickerViewController(forExporting: urls, asCopy: true)
      delegate = RetrodexSavesPicker(promise: promise, game: game, exporting: urls.map(\.lastPathComponent), tempDir: temp)
    } else {
      picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data, .item], asCopy: true)
      picker.allowsMultipleSelection = true
      delegate = RetrodexSavesPicker(promise: promise, game: game, exporting: nil, tempDir: nil)
    }
    current = delegate
    picker.delegate = delegate
    vc.present(picker, animated: true)
  }

  private func finish() {
    if let tempDir { try? FileManager.default.removeItem(at: tempDir) }
    RetrodexSavesPicker.current = nil
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    defer { finish() }
    if let exporting {
      let names = Set(urls.map(\.lastPathComponent))
      promise.resolve(["exported": exporting.filter { names.isEmpty || names.contains($0) }])
    } else {
      let result = RetrodexHandheld.isHandheldGame(game)
        ? RetrodexHandheld.importCartridgeSave(urls, game: game)
        : RetrodexSaves.importFiles(urls, game: game)
      for u in urls { try? FileManager.default.removeItem(at: u) }
      promise.resolve(result)
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    promise.resolve(nil)
    finish()
  }
}
