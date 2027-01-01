import ExpoModulesCore
import Foundation
import UIKit
import UniformTypeIdentifiers

// Export and import of the player's saves on iPhone: the same rules as the
// Android SaveTransfer.java, with the iOS file picker.
enum RetrodexSaves {
  /// The picked files become the game's saves, next to those with other names.
  /// Nothing changes if a copy of the saves of now cannot be made: that is an error.
  static func importFiles(_ urls: [URL], game: URL) throws -> [String: [String]] {
    var files: [(name: String, data: Data)] = []
    var skipped: [String] = []
    for url in urls {
      let name = url.lastPathComponent
      if RetrodexCloudSaves.isSaveName(name), !name.hasPrefix("."), !files.contains(where: { $0.name == name }),
         let data = try? Data(contentsOf: url), !data.isEmpty {
        files.append((name, data))
      } else {
        skipped.append(name)
      }
    }
    if files.isEmpty { return ["imported": [], "skipped": skipped] }
    try RetrodexEngineModule.cloudSaves(game.path).add(files)
    return ["imported": files.map(\.name), "skipped": skipped]
  }
}

/// Opens a system picker, and says so when it does not open. iOS drops a picker
/// asked for while a menu under it is closing, without an error: the promise of
/// the app never ended and the player saw nothing (30/12).
enum RetrodexPickers {
  static func show(_ picker: UIViewController, over vc: UIViewController, tries: Int = 20, failed: @escaping () -> Void) {
    // Something is still opening or closing here: a moment later, on what is left.
    if tries > 0, vc.isBeingDismissed || vc.isBeingPresented || vc.presentedViewController != nil {
      let under = vc.isBeingDismissed ? vc.presentingViewController ?? vc : vc
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { show(picker, over: under, tries: tries - 1, failed: failed) }
      return
    }
    // The system's pickers are another process, and open once that is ready: on
    // a slow device well after a second. One that comes after the app was told
    // it did not open would have nobody to answer to, so it goes away again.
    var opened = false, late = false
    vc.present(picker, animated: true) {
      opened = true
      if late { picker.dismiss(animated: false) }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
      guard !opened, picker.viewIfLoaded?.window == nil else { return }
      late = true
      NSLog("[Retrodex] a picker did not open")
      failed()
    }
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
        : ((try? RetrodexEngineModule.cloudSaves(gamePath).list()) ?? []).map { ($0.url, $0.name) }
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
    RetrodexPickers.show(picker, over: vc) {
      guard current === delegate else { return }
      delegate.finish()
      promise.reject("ERR_NO_SCREEN", "The file picker did not open")
    }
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
      defer { for u in urls { try? FileManager.default.removeItem(at: u) } }
      do {
        let result = try RetrodexHandheld.isHandheldGame(game)
          ? RetrodexHandheld.importCartridgeSave(urls, game: game)
          : RetrodexSaves.importFiles(urls, game: game)
        promise.resolve(result)
      } catch {
        promise.reject("ERR_SAVES", error.localizedDescription)
      }
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    promise.resolve(nil)
    finish()
  }
}
