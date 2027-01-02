import ExpoModulesCore
import UIKit

// iOS side of the engine module (see the Android RetrodexEngineModule.kt for
// the full feature set). First step of the iPhone port: list the games, start
// one with mkxp-z, and the preload script.
public class RetrodexEngineModule: Module {
  public func definition() -> ModuleDefinition {
    Name("RetrodexEngine")

    Events("onExtractProgress", "onGameEnded", "onSavesChanged")

    OnCreate {
      RetrodexPaths.prepare()
      RetrodexEngineLog.keepLastRun()
      RetrodexCrashes.shared.start()
      RetrodexEngineModule.current = self
      RetrodexInGameMenu.observe()
      // Automatic tests on the simulator: start a game without touching the
      // screen (xcrun simctl launch with SIMCTL_CHILD_RETRODEX_AUTOPLAY).
      // RETRODEX_AUTOPLAY_TIMES runs it again after it ends (tests going back
      // to the Library and starting another game).
      let env = ProcessInfo.processInfo.environment
      // Tests the zip import the same way: RETRODEX_IMPORT_ZIP = a zip inside
      // the app's container, imported before the autoplay.
      // Off the main thread: big games take minutes to extract.
      DispatchQueue.global(qos: .userInitiated).async {
        // Several zips are separated by "|"; "game.zip+patch.zip" also applies a patch.
        var imported: String?
        for item in (env["RETRODEX_IMPORT_ZIP"] ?? "").split(separator: "|").map(String.init) where !item.isEmpty {
          let parts = item.split(separator: "+").map(String.init)
          do {
            // The same steps as the Add screen: prepareZip, inspectZip, then import.
            let gameUri = URL(fileURLWithPath: parts[0]).absoluteString
            let gameName = (parts[0] as NSString).lastPathComponent
            let gp = try RetrodexImport.prepareZip(uri: gameUri, want: "game") { _, _, _ in }
            let gi = try RetrodexEngineModule.inspect(uri: gameUri, name: gameName)
            testLog("[retrodex] game zip: inner=\(String(describing: gp["inner"] ?? nil)) kind=\(gi["kind"] ?? "") files=\(gi["files"] ?? "")")
            let path = try RetrodexEngineModule.importAny(uri: gameUri, name: gameName) { _, _, _ in }
            RetrodexImport.release(gameUri)
            let began = Date()
            if try RetrodexEngineModule.openArchive(path, progress: { _, _ in }) {
              testLog("[retrodex] archive ok: opened in \(Int(Date().timeIntervalSince(began))) s")
            }
            testLog("[retrodex] import ok: \(path)")
            imported = path
            if parts.count > 1 {
              let patchUri = URL(fileURLWithPath: parts[1]).absoluteString
              let patchName = (parts[1] as NSString).lastPathComponent
              let pp = try RetrodexImport.prepareZip(uri: patchUri, want: "patch") { _, _, _ in }
              let pi = try RetrodexEngineModule.inspect(uri: patchUri, name: patchName)
              testLog("[retrodex] patch zip: inner=\(String(describing: pp["inner"] ?? nil)) kind=\(pi["kind"] ?? "") files=\(pi["files"] ?? "")")
              let n = try RetrodexEngineModule.applyAny(uri: patchUri, name: patchName, gamePath: path) { _, _, _ in }
              RetrodexImport.release(patchUri)
              testLog("[retrodex] patch ok: \(n) files")
            }
          } catch {
            testLog("[retrodex] import failed: \(item): \(error)")
          }
        }
        // RETRODEX_TEST_UPRIGHT: as with "Upright" chosen in the Settings.
        if env["RETRODEX_TEST_UPRIGHT"] != nil { RetrodexGameLauncher.upright = true }
        // RETRODEX_TEST_PAD_FORGET: every button back where the app puts it.
        // In a start of its own: a place forgotten and saved again the same
        // within one start was not kept (pad.sh, the page of the Settings).
        if env["RETRODEX_TEST_PAD_FORGET"] != nil {
          let kept = UserDefaults.standard
          for key in kept.dictionaryRepresentation().keys where key.hasPrefix("retrodex.pad.") { kept.removeObject(forKey: key) }
          testLog("[retrodex] pad places forgotten")
        }
        // RETRODEX_TEST_PAD_SETUP = "rpg", "gba" or "ds": "Button and screen
        // layout" as the Settings open it, once the app is up.
        if let kind = env["RETRODEX_TEST_PAD_SETUP"], !kind.isEmpty {
          DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
            let opened = RetrodexEmulator.openPadSetup(kind, upright: RetrodexGameLauncher.upright, completion: nil)
            testLog("[retrodex] pad setup \(kind): \(opened ? "opened" : "refused")")
          }
        }
        if let auto = env["RETRODEX_AUTOPLAY"], !auto.isEmpty {
          // "@imported" = the game just imported above. Several games, one per
          // line, are started in turn.
          let games = auto == "@imported" ? [imported ?? ""]
            : auto.split(separator: "\n").map { RetrodexPaths.resolveGame(String($0)) }
          DispatchQueue.main.async {
            RetrodexEngineModule.autoplay(games, times: Int(env["RETRODEX_AUTOPLAY_TIMES"] ?? "") ?? 1)
          }
        }
      }
    }

    Function("getGamesDirectory") { RetrodexPaths.games.path }

    // Where the engine keeps the saves and the settings of a game (src/lib/spare-sound).
    Function("saveFolder") { (gamePath: String) -> String in
      try RetrodexPaths.saveDir(for: URL(fileURLWithPath: gamePath)).path
    }

    Function("isEngineInstalled") { true }

    Function("engineTag") {
      Bundle(for: RetrodexGameLauncher.self).object(forInfoDictionaryKey: "RetrodexEngineTag") as? String ?? "ios"
    }

    Function("listGames") { () -> [[String: String]] in
      let fm = FileManager.default
      return RetrodexImport.installedGames()
        .compactMap { dir -> [String: String]? in
          let ini = dir.appendingPathComponent("Game.ini")
          let meta = RetrodexImport.readMeta(dir)
          let system = (meta["system"] as? String).flatMap { RetrodexHandheld.isRomSystem($0) ? $0 : nil }
          // A name given in the Library (Rename) wins over the game's own.
          let named = (meta["title"] as? String).flatMap { $0.isEmpty ? nil : $0 }
          var game = [
            "folder": dir.lastPathComponent,
            "path": dir.path,
            "title": named ?? (system == nil ? RetrodexPaths.readTitle(ini) : nil) ?? dir.lastPathComponent,
            "system": system ?? "rgss",
          ]
          if system != nil {
            let icon = dir.appendingPathComponent("cover.png")
            if fm.fileExists(atPath: icon.path) { game["cover"] = icon.path }
          } else if let cover = RetrodexPaths.findCover(dir) {
            game["cover"] = cover
          }
          for (k, v) in RetrodexArt.listFields(dir) { game[k] = v }
          game["versionKey"] = RetrodexEngineModule.versionKey(meta)
          for key in ["patchLanguage", "patchAuthor", "versions"] {
            if let v = meta[key] as? String, !v.isEmpty { game[key] = v }
          }
          if let system {
            // What titles.ts names a GBA/GB/DS game from.
            for key in ["romCrc", "romTitle", "source", "patchName", "patchSource"] {
              if let v = meta[key] as? String, !v.isEmpty { game[key] = v }
            }
            for key in ["renamed", "described"] where (meta[key] as? Bool) == true { game[key] = "1" }
            if let rom = meta["rom"] as? String,
               let header = RetrodexHandheld.checkHeader(dir.appendingPathComponent(rom), system) {
              game["headerCode"] = header.code
            }
            let cheats = (try? String(contentsOf: RetrodexHandheld.cheatsFile(dir), encoding: .utf8)) ?? ""
            let on = cheats.split(separator: "\n").filter { $0.hasPrefix("+ ") }.count
            if on > 0 { game["cheatsOn"] = String(on) }
          }
          return game
        }
    }

    // Preload script shipped inside the JS bundle (updatable with EAS Update),
    // preferred over the copy inside the app.
    Function("setPreload") { (source: String) in
      let out = RetrodexPaths.support.appendingPathComponent(RetrodexPaths.preloadOtaName)
      if source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        try? FileManager.default.removeItem(at: out)
        return
      }
      // The first line says the app's language ($RETRODEX_LANG = 'it'): the
      // in-game menu uses it too.
      if let m = source.range(of: #"^\$RETRODEX_LANG = '([a-z]{2,3})'"#, options: .regularExpression) {
        let lang = source[m].split(separator: "'")[1]
        RetrodexGameLauncher.setEngineEnv("RETRODEX_LANG", value: String(lang))
      }
      let data = Data(source.utf8)
      if let old = try? Data(contentsOf: out), old == data { return }
      try data.write(to: out, options: .atomic)
    }

    // MARK: Error reports (sent by src/lib/error-report.ts, like on Android)

    Function("listErrorReports") { () -> [[String: String]] in
      RetrodexReports.list()
    }

    Function("deleteErrorReport") { (id: String) in
      RetrodexReports.delete(id)
    }

    Function("saveErrorReport") { (json: String) in
      RetrodexReports.save(json)
    }

    // The choice in the Settings, told before each start.
    Function("setUpright") { (on: Bool) in
      RetrodexGameLauncher.upright = on
    }

    // The picture filter of GBA and DS games, also in a game's menu.
    Function("listFilters") { () -> [String] in RetrodexEmulator.filters }
    Function("getFilter") { () -> String in RetrodexEmulator.filter }
    Function("setFilter") { (name: String) in
      RetrodexEmulator.filter = name
    }

    // "Button and screen layout" from the Settings: the page a game's menu
    // opens, for the games of a kind ("rpg", "gba", "ds"), with no game running.
    // `language`: the app's, which the page reads as a game's menu does
    // (RETRODEX_LANG). A game sets it when it starts, and none may have yet.
    Function("openPadSetup") { (kind: String, upright: Bool, language: String) in
      RetrodexGameLauncher.setEngineEnv("RETRODEX_LANG", value: language)
      DispatchQueue.main.async { _ = RetrodexEmulator.openPadSetup(kind, upright: upright, completion: nil) }
    }

    // The page with the look of the subtitles; answers whether they are on when it closes.
    AsyncFunction("subtitlesMenu") { (from: String, to: String, on: Bool, lookOnly: Bool, promise: Promise) in
      guard var top = RetrodexEmulator.appWindow()?.rootViewController else { return promise.resolve(on) }
      while let over = top.presentedViewController, !over.isBeingDismissed { top = over }
      RetrodexSubtitles.openMenu(from: top, languages: [from, to], on: on, lookOnly: lookOnly, changed: nil) { promise.resolve($0) }
    }.runOnQueue(.main)

    Function("launchGame") { (path: String) in
      try RetrodexEngineModule.startGame(path: path)
    }

    // GBA and DS games too: without this, the Library says that a new app is needed.
    Function("startsOnMainThread") { true }

    // MARK: Importing games and patches from a zip (see RetrodexImport.swift)

    AsyncFunction("pickZip") { (promise: Promise) in
      RetrodexZipPicker.present(from: self.appContext?.utilities?.currentViewController(), promise: promise)
    }.runOnQueue(.main)

    AsyncFunction("prepareZip") { (uri: String, size: Double, want: String) -> [String: Any?] in
      try RetrodexImport.prepareZip(uri: uri, want: want) { done, total, phase in
        self.sendEvent("onExtractProgress", ["path": uri, "phase": phase, "done": Double(done), "total": Double(total)])
      }
    }

    Function("releaseZip") { (uri: String) in
      RetrodexImport.release(uri)
    }

    AsyncFunction("inspectZip") { (uri: String, name: String) -> [String: Any?] in
      try RetrodexEngineModule.inspect(uri: uri, name: name)
    }

    AsyncFunction("importZip") { (uri: String, name: String, size: Double) -> String in
      try RetrodexEngineModule.importAny(uri: uri, name: name) { done, total, files in
        self.sendEvent("onExtractProgress", ["path": uri, "done": Double(done), "total": Double(total), "files": files])
      }
    }

    AsyncFunction("applyPatch") { (uri: String, name: String, size: Double, gamePath: String) -> Int in
      try RetrodexEngineModule.applyAny(uri: uri, name: name, gamePath: gamePath) { done, total, files in
        self.sendEvent("onExtractProgress", ["path": uri, "done": Double(done), "total": Double(total), "files": files])
      }
    }

    // Takes the files out of an archive only the game's own program reads
    // (RetrodexVoidArchive). False when the game has none.
    AsyncFunction("openArchive") { (gamePath: String) -> Bool in
      try RetrodexEngineModule.openArchive(gamePath) { done, total in
        self.sendEvent("onExtractProgress", ["path": gamePath, "done": Double(done), "total": Double(total), "files": 0])
      }
    }

    AsyncFunction("deleteGame") { (path: String) in
      try RetrodexImport.deleteGame(path: path)
    }

    // A name shown in the Library ('' = the game's own name again).
    AsyncFunction("renameGame") { (gamePath: String, title: String) in
      let game = URL(fileURLWithPath: gamePath)
      guard RetrodexHandheld.isGameDir(game) else {
        throw Exception(name: "ERR_NO_GAME", description: "Not a game: \(gamePath)", code: "ERR_NO_GAME")
      }
      let clean = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
      RetrodexImport.writeMeta(game) { meta in
        if clean.isEmpty {
          meta["title"] = nil
          meta["renamed"] = nil
        } else {
          meta["title"] = clean
          meta["renamed"] = true
        }
      }
    }

    // The player's cheats for a GBA or DS game (src/lib/cheats/core.ts): '' without any.
    AsyncFunction("readCheats") { (gamePath: String) -> String in
      let file = RetrodexHandheld.cheatsFile(URL(fileURLWithPath: gamePath))
      guard FileManager.default.fileExists(atPath: file.path) else { return "" }
      return try String(contentsOf: file, encoding: .utf8)
    }

    // With copyFirst the saves of now become a safety copy before the first
    // cheat goes on: without it nothing changes.
    AsyncFunction("writeCheats") { (gamePath: String, text: String, copyFirst: Bool) in
      let game = URL(fileURLWithPath: gamePath)
      guard RetrodexHandheld.isHandheldGame(game) else {
        throw Exception(name: "ERR_NO_GAME", description: "Not a ROM: \(gamePath)", code: "ERR_NO_GAME")
      }
      if copyFirst { try RetrodexEngineModule.cloudSaves(gamePath).snapshot() }
      try Data(text.utf8).write(to: RetrodexHandheld.cheatsFile(game), options: .atomic)
    }

    // Keeps the name found by titles.ts, never over the player's, and the
    // language of games added by older versions.
    AsyncFunction("describeRom") { (gamePath: String, crc: String, title: String) in
      let game = URL(fileURLWithPath: gamePath)
      let before = RetrodexImport.readMeta(game)
      guard RetrodexHandheld.isHandheldGame(game), let rom = before["rom"] as? String, let system = before["system"] as? String else {
        throw Exception(name: "ERR_NO_GAME", description: "Not a ROM: \(gamePath)", code: "ERR_NO_GAME")
      }
      let known = (before["patchLanguage"] as? String).flatMap { $0.isEmpty ? nil : $0 }
      let language = known ?? RetrodexHandheld.romLanguage(game.appendingPathComponent(rom), system)
      // With another checksum a patch arrived meanwhile: it is another game now.
      guard (RetrodexImport.readMeta(game)["romCrc"] as? String) == crc else { return }
      RetrodexImport.writeMeta(game) { meta in
        if (meta["renamed"] as? Bool) != true, !title.isEmpty { meta["title"] = title }
        if let language { meta["patchLanguage"] = language }
        meta["described"] = true
      }
    }

    // The lines of the game's files that may say its version (versions.ts).
    AsyncFunction("versionFacts") { (gamePath: String) -> [String: Any] in
      try RetrodexEngineModule.versionFacts(URL(fileURLWithPath: gamePath))
    }

    // Keeps what versions.ts found, unless the game changed meanwhile.
    AsyncFunction("keepVersions") { (gamePath: String, key: String, versions: String) in
      let game = URL(fileURLWithPath: gamePath)
      guard RetrodexHandheld.isGameDir(game) else { throw cloudError("Not a game: \(gamePath)") }
      guard RetrodexEngineModule.versionKey(RetrodexImport.readMeta(game)) == key else { return }
      RetrodexImport.writeMeta(game) { $0["versions"] = versions }
    }

    // The same lines from the readme and changelog of a picked patch.
    AsyncFunction("patchTexts") { (uri: String) -> [String] in
      try RetrodexImport.patchTexts(uri: uri)
    }

    // Called once the patch is in the game.
    AsyncFunction("keepPatchTexts") { (gamePath: String, lines: [String]) in
      let game = URL(fileURLWithPath: gamePath)
      guard RetrodexHandheld.isGameDir(game) else { throw cloudError("Not a game: \(gamePath)") }
      RetrodexImport.writeMeta(game) { meta in
        meta["versionTexts"] = ["of": RetrodexEngineModule.versionBase(meta), "lines": lines] as [String: Any]
      }
    }

    // GBA / GB / DS games (RetrodexEmulator.mm).
    // Installers made with Inno Setup are opened like an archive.
    Function("readsInstallers") { true }
    Function("emulatorsInstalled") { RetrodexEmulator.coresInstalled() }

    // "Players online": on iOS the app stays in the foreground during a game
    // and keeps sending its own signals, so the engine has nothing to do.
    Function("setOnlineSession") { (_: String) in }

    // MARK: Cover art (see RetrodexArt.swift)

    Function("canManageArt") { true }

    AsyncFunction("downloadArt") { (gamePath: String, kind: String, url: String, credit: String?) async throws -> String? in
      try await RetrodexArt.download(gamePath: gamePath, kind: kind, url: url, credit: credit)
    }

    AsyncFunction("pickCover") { (gamePath: String, promise: Promise) in
      RetrodexCoverPicker.present(gamePath: gamePath, from: self.appContext?.utilities?.currentViewController(), promise: promise)
    }.runOnQueue(.main)

    AsyncFunction("clearArt") { (gamePath: String, kind: String) in
      RetrodexArt.clear(gamePath: gamePath, kind: kind)
    }

    // MARK: Saves (see RetrodexSaves.swift)

    Function("canManageSaves") { true }

    // Cloud saves (see RetrodexCloudSaves.swift and src/cloud)

    Function("canSyncSaves") { true }

    AsyncFunction("gameInfo") { (gamePath: String) -> [String: String] in
      try RetrodexEngineModule.gameInfo(URL(fileURLWithPath: gamePath))
    }

    AsyncFunction("listSaves") { (gamePath: String) -> [[String: Any]] in
      try RetrodexEngineModule.cloudSaves(gamePath).list().map {
        ["name": $0.name, "size": Double($0.size), "mtime": $0.mtime, "sha": RetrodexCloudSaves.sha256(try Data(contentsOf: $0.url))]
      }
    }

    AsyncFunction("readSave") { (gamePath: String, name: String) -> String in
      guard let item = try RetrodexEngineModule.cloudSaves(gamePath).list().first(where: { $0.name == name }) else {
        throw cloudError("Save not found: \(name)")
      }
      return try Data(contentsOf: item.url).base64EncodedString()
    }

    AsyncFunction("replaceSaves") { (gamePath: String, files: [[String: String]]) in
      var content: [(name: String, data: Data)] = []
      for f in files {
        guard let name = f["name"], let data = Data(base64Encoded: f["data"] ?? "", options: .ignoreUnknownCharacters),
              RetrodexCloudSaves.sha256(data) == f["sha"] else { throw cloudError("Damaged download") }
        content.append((name, data))
      }
      try RetrodexEngineModule.cloudSaves(gamePath).replace(content)
    }

    // The safety copies kept on this device, newest first: [{ id, savedAt, names }].
    AsyncFunction("listSaveCopies") { (gamePath: String) -> [[String: Any]] in
      let saves = try RetrodexEngineModule.cloudSaves(gamePath)
      return saves.copies().map { copy in
        let files = saves.files(of: copy)
        return ["id": String(copy), "savedAt": files.map(\.mtime).max() ?? 0, "names": files.map(\.name)]
      }
    }

    AsyncFunction("restoreSaveCopy") { (gamePath: String, id: String) in
      try RetrodexEngineModule.cloudSaves(gamePath).restore(Int64(id) ?? -1)
    }

    // While a game runs, "onSavesChanged" when it writes a save; '' stops.
    Function("watchSaves") { (gamePath: String) in
      if gamePath.isEmpty {
        self.gameWatch.stop()
      } else {
        self.gameWatch.start(try RetrodexEngineModule.cloudSaves(gamePath)) { [weak self] in
          self?.sendEvent("onSavesChanged", ["path": gamePath])
        }
      }
    }

    AsyncFunction("exportSaves") { (gamePath: String, promise: Promise) in
      RetrodexSavesPicker.present(export: true, gamePath: gamePath, from: self.appContext?.utilities?.currentViewController(), promise: promise)
    }.runOnQueue(.main)

    AsyncFunction("importSaves") { (gamePath: String, promise: Promise) in
      RetrodexSavesPicker.present(export: false, gamePath: gamePath, from: self.appContext?.utilities?.currentViewController(), promise: promise)
    }.runOnQueue(.main)

    AsyncFunction("setPatchInfo") { (gamePath: String, patchName: String, language: String?, author: String?) in
      let game = URL(fileURLWithPath: gamePath)
      guard RetrodexHandheld.isGameDir(game) else {
        throw Exception(name: "ERR_NO_GAME", description: "Game.ini not found in \(gamePath)", code: "ERR_NO_GAME")
      }
      RetrodexImport.writeMeta(game) { meta in
        meta["patchName"] = patchName
        meta["patchLanguage"] = (language?.isEmpty ?? true) ? nil : language
        meta["patchAuthor"] = (author?.isEmpty ?? true) ? nil : author
      }
    }
  }

  private let gameWatch = RetrodexGameWatch()

  /// Fingerprints already computed (path -> what they were computed from, result).
  private static var fingerprints: [String: (stamp: String, fp: String)] = [:]
  private static let fingerprintLock = NSLock()

  static func cloudSaves(_ gamePath: String) throws -> RetrodexCloudSaves {
    let game = URL(fileURLWithPath: gamePath)
    guard RetrodexHandheld.isGameDir(game) else { throw cloudError("Not a game: \(gamePath)") }
    let meta = RetrodexImport.readMeta(game)
    return RetrodexCloudSaves(
      game: game,
      saves: try RetrodexPaths.saveDir(for: game),
      backups: try RetrodexPaths.saveBackups(for: game),
      handheld: RetrodexHandheld.isHandheldGame(game),
      installedAt: max((meta["importedAt"] as? Double) ?? 0, (meta["patchedAt"] as? Double) ?? 0))
  }

  /// Runs [install], which puts files over an installed game, without touching the player's saves.
  static func keepingSaves<T>(_ game: URL?, _ install: () throws -> T) throws -> T {
    guard let game, RetrodexHandheld.isGameDir(game) else { return try install() }
    let beside = try cloudSaves(game.path).protect()
    let result = Result { try install() }
    try cloudSaves(game.path).installed(beside)
    try RetrodexCloudSaves.giveBack(beside)
    return try result.get()
  }

  /// Changes with the game and its patch: what was found for another key is looked for again.
  static func versionBase(_ meta: [String: Any]) -> String {
    let time = { (key: String) in String(Int64((meta[key] as? Double) ?? 0)) }
    return [time("importedAt"), time("patchedAt"), meta["patchName"] as? String ?? ""].joined(separator: "|")
  }

  /// Lines of the patch's own papers, unless they are of an older patch.
  private static func patchTexts(_ meta: [String: Any]) -> [String]? {
    guard let kept = meta["versionTexts"] as? [String: Any], kept["of"] as? String == versionBase(meta) else { return nil }
    return kept["lines"] as? [String]
  }

  static func versionKey(_ meta: [String: Any]) -> String {
    versionBase(meta) + "|" + (patchTexts(meta).map { String($0.count) } ?? "-")
  }

  /// What versions.ts needs to say which version of the game and of the patch this is.
  static func versionFacts(_ game: URL) throws -> [String: Any] {
    guard RetrodexHandheld.isGameDir(game) else { throw cloudError("Not a game: \(game.path)") }
    let meta = RetrodexImport.readMeta(game)
    let rom = RetrodexHandheld.isHandheldGame(game)
    let system = rom ? (meta["system"] as? String ?? "") : "rgss"
    var facts: [String: Any] = [
      "system": system,
      "code": rom ? [] : try RetrodexVersionFacts.code(game),
      "texts": rom ? [] : try RetrodexVersionFacts.texts(game),
      "patchTexts": patchTexts(meta) ?? [],
      "rom": system == "gba" ? try RetrodexVersionFacts.rom(game.appendingPathComponent(meta["rom"] as? String ?? "")) : [],
      "folder": game.lastPathComponent,
    ]
    for key in ["source", "patchName", "patchSource", "patchLanguage"] {
      if let v = meta[key] as? String, !v.isEmpty { facts[key] = v }
    }
    if !rom, let title = RetrodexPaths.readTitle(game.appendingPathComponent("Game.ini")) { facts["iniTitle"] = title }
    return facts
  }

  static func gameInfo(_ game: URL) throws -> [String: String] {
    guard RetrodexHandheld.isGameDir(game) else { throw cloudError("Not a game: \(game.path)") }
    let meta = RetrodexImport.readMeta(game)
    let rom = RetrodexHandheld.isHandheldGame(game)
    var info: [String: String] = ["system": rom ? (meta["system"] as? String ?? "") : "rgss"]
    for key in ["source", "patchName", "patchLanguage"] + (rom ? ["romCode", "romTitle"] : []) {
      if let v = meta[key] as? String, !v.isEmpty { info[key] = v }
    }
    if rom {
      guard let crc = meta["romCrc"] as? String, !crc.isEmpty else { throw cloudError("ROM without checksum") }
      info["fp"] = crc
      return info
    }
    if let title = RetrodexPaths.readTitle(game.appendingPathComponent("Game.ini")) { info["iniTitle"] = title }
    let stamp = RetrodexFingerprint.stamp(game)
    fingerprintLock.lock()
    let known = fingerprints[game.path]
    fingerprintLock.unlock()
    if let known, known.stamp == stamp {
      info["fp"] = known.fp
      return info
    }
    let fp = try RetrodexFingerprint.of(game)
    fingerprintLock.lock()
    fingerprints[game.path] = (stamp, fp)
    fingerprintLock.unlock()
    info["fp"] = fp
    return info
  }

  static func autoplay(_ games: [String], times: Int) {
    guard times > 0, let path = games.first else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
      NSLog("[Retrodex] autoplay %@ (%d left)", path, times)
      try? startGame(path: path) { autoplay(Array(games.dropFirst()) + [path], times: times - 1) }
    }
  }

  static weak var current: RetrodexEngineModule?

  // A ROM or ROM patch (GBA/DS), else an RPG Maker game or patch.
  static func inspect(uri: String, name: String) throws -> [String: Any?] {
    if let rom = try RetrodexHandheld.inspect(uri: uri, name: name) { return rom }
    return try RetrodexImport.inspectZip(uri: uri, name: name)
  }

  static func importAny(uri: String, name: String, progress: @escaping (Int64, Int64, Int) -> Void) throws -> String {
    // Those of before keep their saves, whatever the new one is called.
    try RetrodexPaths.saveFolders.settle()
    if let rom = try RetrodexHandheld.importRom(uri: uri, pickedName: name, progress: progress) { return rom }
    let folder = RetrodexImport.folder(uri: uri, pickedName: name)
    let old = RetrodexImport.findGameFolder(folder)
    let path = try keepingSaves(old) {
      try RetrodexImport.importZip(uri: uri, pickedName: name, progress: progress)
    }
    if old == nil {
      let saves = try cloudSaves(path)
      saves.installed([])
      let game = URL(fileURLWithPath: path)
      if RetrodexPaths.saveFolders.isOwn(game) { try saves.shelve() }
      // Without them the game is installed all the same, and the other one keeps its saves.
      do { try offerSavesOfOtherVersion(game) } catch { NSLog("[Retrodex] saves of the other version not offered: %@", "\(error)") }
    }
    return path
  }

  /// [game] is another version of one that stays installed (same folder name
  /// inside, and same title if that is just "Game"): its saves are offered as
  /// a safety copy.
  private static func offerSavesOfOtherVersion(_ game: URL) throws {
    func title(_ g: URL) -> String? { RetrodexPaths.readTitle(g.appendingPathComponent("Game.ini")) }
    let any = game.lastPathComponent.lowercased() != "game", name = title(game)
    let own = game.standardizedFileURL.path
    let others = try RetrodexImport.installedGames()
      .filter {
        $0.standardizedFileURL.path != own && $0.lastPathComponent == game.lastPathComponent
          && !RetrodexHandheld.isHandheldGame($0) && (any || title($0) == name)
      }
      .map { try cloudSaves($0.path).list() }
      .filter { !$0.isEmpty }
    func last(_ saves: [RetrodexCloudSaves.Item]) -> Double { saves.map(\.mtime).max() ?? 0 }
    if let newest = others.max(by: { last($0) < last($1) }) { try cloudSaves(game.path).offer(newest) }
  }

  static func applyAny(uri: String, name: String, gamePath: String, progress: @escaping (Int64, Int64, Int) -> Void) throws -> Int {
    let game = URL(fileURLWithPath: gamePath)
    return try keepingSaves(game) {
      if RetrodexHandheld.isHandheldGame(game) {
        return try RetrodexHandheld.applyRomPatch(uri: uri, pickedName: name, game: game, progress: progress)
      }
      return try RetrodexImport.applyPatch(uri: uri, pickedName: name, gamePath: gamePath, progress: progress)
    }
  }

  static func openArchive(_ gamePath: String, progress: (Int64, Int64) -> Void) throws -> Bool {
    let game = URL(fileURLWithPath: gamePath)
    guard RetrodexHandheld.isGameDir(game) else {
      throw Exception(name: "ERR_NO_GAME", description: "Not a game: \(gamePath)", code: "ERR_NO_GAME")
    }
    if RetrodexHandheld.isHandheldGame(game) || !RetrodexVoidArchive.isThere(game) { return false }
    do {
      return try keepingSaves(game) { try RetrodexVoidArchive.unpack(game, progress: progress) }
    } catch let e as RetrodexVoidArchive.Stop {
      throw Exception(name: e.code, description: e.message, code: e.code)
    }
  }

  static func gameEnded(_ path: String) {
    current?.sendEvent("onGameEnded", ["path": path])
  }

  static func startGame(path: String, ended: (() -> Void)? = nil) throws {
    let dir = URL(fileURLWithPath: path)
    // Before anything is touched: the game that runs keeps its state.
    guard !RetrodexGameLauncher.isRunning, !RetrodexEmulator.isBusy else {
      throw Exception(name: "ERR_GAME_RUNNING", description: "A game is already running", code: "ERR_GAME_RUNNING")
    }
    // Whatever happens during the game, the saves of before are kept.
    do { try cloudSaves(path).snapshot() } catch { NSLog("[Retrodex] no safety copy of the saves: %@", "\(error)") }
    if RetrodexHandheld.isHandheldGame(dir) {
      RetrodexAppDelegateSubscriber.gameRunning = true
      do {
        try RetrodexHandheld.launch(dir) {
          RetrodexAppDelegateSubscriber.gameRunning = false
          gameEnded(path)
          ended?()
        }
      } catch {
        RetrodexAppDelegateSubscriber.gameRunning = false
        throw error
      }
      return
    }
    guard FileManager.default.fileExists(atPath: dir.appendingPathComponent("Game.ini").path) else {
      throw Exception(name: "ERR_NO_GAME", description: "Game.ini not found in \(path)", code: "ERR_NO_GAME")
    }
    // Games imported by older builds still have decomposed file names (see
    // RetrodexImport.composeNames): fixed once, before the first start.
    if RetrodexImport.readMeta(dir)["namesComposed"] == nil {
      RetrodexImport.composeNames(dir)
      RetrodexImport.writeMeta(dir) { $0["namesComposed"] = true }
    }
    RetrodexPaths.installEngineFiles()
    let saves = try RetrodexPaths.saveDir(for: dir)
    RetrodexInGameMenu.gamePath = dir.path
    RetrodexEngineLog.begin(game: RetrodexInGameMenu.gamePath ?? "")
    RetrodexGameLauncher.setEngineEnv("RETRODEX_SAVE_DIR", value: saves.path)
    RetrodexAppDelegateSubscriber.gameRunning = true
    let started = RetrodexGameLauncher.launchGame(atPath: dir.path) { _ in
      RetrodexAppDelegateSubscriber.gameRunning = false
      gameEnded(path)
      ended?()
    }
    if !started {
      RetrodexAppDelegateSubscriber.gameRunning = RetrodexGameLauncher.isRunning
      throw Exception(name: "ERR_GAME_RUNNING", description: "A game is already running", code: "ERR_GAME_RUNNING")
    }
  }
}

/// Folders used by the engine, inside the app's own container.
enum RetrodexPaths {
  static let preloadOtaName = "win32_wrap.ota.rb"

  /// Library/Application Support/retrodex (not visible in the Files app).
  static var support: URL {
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return base.appendingPathComponent("retrodex", isDirectory: true)
  }

  static var games: URL { support.appendingPathComponent("games", isDirectory: true) }

  static func prepare() {
    for dir in [support, games] {
      try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
  }

  /// A game folder given as an absolute path or as a folder name in games/.
  static func resolveGame(_ name: String) -> String {
    let dir = name.hasPrefix("/") ? URL(fileURLWithPath: name) : games.appendingPathComponent(name)
    return (RetrodexImport.findGameFolder(dir) ?? dir).path
  }

  static var saveFolders: RetrodexSaveFolders {
    RetrodexSaveFolders(root: support, gameRoot: games) { RetrodexImport.installedGames() }
  }

  static func saveDir(for game: URL) throws -> URL {
    let dir = support.appendingPathComponent("saves", isDirectory: true)
      .appendingPathComponent(try saveFolders.of(game), isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  /// Copies of the saves replaced by a cloud save.
  static func saveBackups(for game: URL) throws -> URL {
    support.appendingPathComponent("save-backups", isDirectory: true)
      .appendingPathComponent(try saveFolders.of(game), isDirectory: true)
  }

  /// Copies the preload script and rbconfig.rb from the app bundle and tells
  /// the engine where they are (RETRODEX_PRELOAD, RETRODEX_RUBYLIB).
  static func installEngineFiles() {
    prepare()
    let fm = FileManager.default
    let assets = Bundle(for: RetrodexGameLauncher.self).url(forResource: "RetrodexEngineAssets", withExtension: "bundle")
      .flatMap { Bundle(url: $0) }

    let ota = support.appendingPathComponent(preloadOtaName)
    #if targetEnvironment(simulator)
    // Compatibility check on the simulator (.github/workflows/ios-games.yml):
    // a preload with the check tools, given by the test with
    // SIMCTL_CHILD_RETRODEX_TEST_PRELOAD. The app's own preload stays as it is.
    if let test = ProcessInfo.processInfo.environment["RETRODEX_TEST_PRELOAD"], fm.fileExists(atPath: test) {
      RetrodexGameLauncher.setEngineEnv("RETRODEX_PRELOAD", value: test)
    } else if let size = (try? fm.attributesOfItem(atPath: ota.path))?[.size] as? NSNumber, size.intValue > 0 {
      RetrodexGameLauncher.setEngineEnv("RETRODEX_PRELOAD", value: ota.path)
    } else if let src = assets?.url(forResource: "win32_wrap", withExtension: "rb") {
      let out = support.appendingPathComponent("win32_wrap.rb")
      try? fm.removeItem(at: out)
      if (try? fm.copyItem(at: src, to: out)) != nil {
        RetrodexGameLauncher.setEngineEnv("RETRODEX_PRELOAD", value: out.path)
      }
    }
    #else
    if let size = (try? fm.attributesOfItem(atPath: ota.path))?[.size] as? NSNumber, size.intValue > 0 {
      RetrodexGameLauncher.setEngineEnv("RETRODEX_PRELOAD", value: ota.path)
    } else if let src = assets?.url(forResource: "win32_wrap", withExtension: "rb") {
      let out = support.appendingPathComponent("win32_wrap.rb")
      try? fm.removeItem(at: out)
      if (try? fm.copyItem(at: src, to: out)) != nil {
        RetrodexGameLauncher.setEngineEnv("RETRODEX_PRELOAD", value: out.path)
      }
    }
    #endif

    if let src = assets?.url(forResource: "rbconfig", withExtension: "rb") {
      let dir = support.appendingPathComponent("ruby", isDirectory: true)
      try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
      let out = dir.appendingPathComponent("rbconfig.rb")
      try? fm.removeItem(at: out)
      if (try? fm.copyItem(at: src, to: out)) != nil {
        RetrodexGameLauncher.setEngineEnv("RETRODEX_RUBYLIB", value: dir.path)
      }
    }
  }

  /// Title= from Game.ini (UTF-8, or the Windows code page of old games).
  static func readTitle(_ ini: URL) -> String? {
    guard let data = try? Data(contentsOf: ini) else { return nil }
    let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) ?? ""
    for line in text.components(separatedBy: .newlines) {
      let parts = line.split(separator: "=", maxSplits: 1)
      if parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "title" {
        let title = parts[1].trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? nil : title
      }
    }
    return nil
  }

  /// Title-screen image (Graphics/Titles), as on Android.
  static func findCover(_ game: URL) -> String? {
    let fm = FileManager.default
    func child(_ dir: URL, _ name: String) -> URL? {
      ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
        .first { $0.lastPathComponent.lowercased() == name }
    }
    guard let graphics = child(game, "graphics"), let titles = child(graphics, "titles") else { return nil }
    let images = ((try? fm.contentsOfDirectory(at: titles, includingPropertiesForKeys: [.fileSizeKey])) ?? [])
      .filter { ["png", "jpg", "jpeg", "bmp"].contains($0.pathExtension.lowercased()) }
    func size(_ u: URL) -> Int { (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }
    func stem(_ u: URL) -> String { u.deletingPathExtension().lastPathComponent.lowercased() }
    for a in ["poster", "cover", "keyart", "key_art", "artwork", "title"] {
      if let hit = images.first(where: { stem($0) == a }) { return hit.path }
    }
    return (images.filter { stem($0).contains("title") }.max { size($0) < size($1) }
      ?? images.max { size($0) < size($1) })?.path
  }
}

/// "Import saves" / "Export saves" in the in-game menu (RetrodexGamepad.mm):
/// the same pickers as the Library, shown over the game. "Report a problem"
/// (RPG and GBA/DS menus): a report of the player, sent from the Library.
enum RetrodexInGameMenu {
  private static var observer: NSObjectProtocol?
  static var gamePath: String?

  static func observe() {
    guard observer == nil else { return }
    observer = NotificationCenter.default.addObserver(
      forName: Notification.Name("RetrodexInGameMenu"), object: nil, queue: .main
    ) { note in
      guard let path = gamePath, let vc = note.object as? UIViewController else { return }
      if (note.userInfo?["action"] as? String) == "report" {
        var report: [String: Any] = [
          "kind": "user_report",
          "message": "Problem reported by the player",
          "game_path": path,
          "extra": note.userInfo?["extra"] as? [String: Any] ?? [:],
        ]
        // GBA/DS bring their own log, an RPG game has the engine's.
        let log = note.userInfo?["log"] as? String ?? RetrodexEngineLog.tail()
        if !log.isEmpty { report["log_tail"] = String(log.suffix(8000)) }
        if let data = try? JSONSerialization.data(withJSONObject: report), let json = String(data: data, encoding: .utf8) {
          RetrodexReports.save(json)
        }
        return
      }
      let export = (note.userInfo?["action"] as? String) == "export"
      RetrodexSavesPicker.present(export: export, gamePath: path, from: vc, reply: .init(
        resolve: { result in
          let r = result as? [String: Any]
          let n = ((r?["exported"] ?? r?["imported"]) as? [String])?.count
          if let n { NSLog("[Retrodex] in-game saves %@: %d", export ? "export" : "import", n) }
        },
        reject: { code, message in NSLog("[Retrodex] in-game saves failed: %@ %@", code, message) }
      ))
    }
  }
}

/// Error reports waiting to be sent: one JSON file each, newest 20 kept.
enum RetrodexReports {
  static var dir: URL { RetrodexPaths.support.appendingPathComponent("reports", isDirectory: true) }

  static func save(_ json: String) {
    guard var report = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else { return }
    if report["occurred_at"] == nil {
      report["occurred_at"] = ISO8601DateFormatter().string(from: Date())
    }
    // The exact model (e.g. "iPad13,18"): React Native only says "pad"/"phone".
    var info = utsname()
    uname(&info)
    let machine = withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    var extra = report["extra"] as? [String: Any] ?? [:]
    extra["ios_model"] = machine
    // Both slow the processor down: a slow game may be only that.
    extra["low_power"] = ProcessInfo.processInfo.isLowPowerModeEnabled
    extra["thermal"] = ProcessInfo.processInfo.thermalState.rawValue
    report["extra"] = extra
    guard let data = try? JSONSerialization.data(withJSONObject: report) else { return }
    let fm = FileManager.default
    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    let id = "\(Int64(Date().timeIntervalSince1970 * 1000))-\(UUID().uuidString.prefix(8))"
    try? data.write(to: dir.appendingPathComponent(id + ".json"), options: .atomic)
    let all = list()
    for old in all.prefix(max(0, all.count - 20)) { delete(old["id"] ?? "") }
  }

  static func list() -> [[String: String]] {
    let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
    return files.filter { $0.pathExtension == "json" }
      .sorted { $0.lastPathComponent < $1.lastPathComponent }
      .compactMap { f in
        guard let json = try? String(contentsOf: f, encoding: .utf8) else { return nil }
        return ["id": f.deletingPathExtension().lastPathComponent, "json": json]
      }
  }

  static func delete(_ id: String) {
    guard !id.isEmpty, !id.contains("/"), !id.contains("..") else { return }
    try? FileManager.default.removeItem(at: dir.appendingPathComponent(id + ".json"))
  }
}

/// The engine's last log lines (engine/ios/patches/0110), for the reports.
enum RetrodexEngineLog {
  private static let lock = NSLock()
  private static var lines: [String] = []

  static func add(_ line: String) {
    lock.lock()
    defer { lock.unlock() }
    lines.append(String(line.prefix(1000)))
    try? disk?.write(contentsOf: Data((line.prefix(1000) + "\n").utf8))
    if lines.count > 400 { lines.removeFirst(200) }
  }

  static func tail() -> String {
    lock.lock()
    defer { lock.unlock() }
    return lines.joined(separator: "\n")
  }

  // The same lines on disk, for a crash: the next start finds them.
  private static var file: URL { RetrodexPaths.support.appendingPathComponent("engine-log.txt") }
  private static var disk: FileHandle?
  private(set) static var lastRun: (game: String, log: String)?

  /// A new game: its path is the file's first line.
  static func begin(game: String) {
    lock.lock()
    defer { lock.unlock() }
    lines = []
    try? disk?.close()
    try? Data((game + "\n").utf8).write(to: file)
    disk = try? FileHandle(forWritingTo: file)
    _ = try? disk?.seekToEnd()
  }

  /// At the start of the app, before a game writes a new log.
  static func keepLastRun() {
    guard let text = try? String(decoding: Data(contentsOf: file), as: UTF8.self),
          let end = text.firstIndex(of: "\n") else { return }
    lastRun = (String(text[..<end]), String(text[text.index(after: end)...].suffix(20000)))
  }
}

/// Called by the engine, from any of its threads, for each line of its log.
@_cdecl("RetrodexOnLog")
func retrodexOnLog(_ line: UnsafePointer<CChar>?) {
  if let line { RetrodexEngineLog.add(String(cString: line)) }
}

/// Called by the engine (engine/ios/patches/0108) when it shows an error
/// dialog, e.g. a Ruby exception that stops the game: saved as a report like
/// the Android engine's dialogs (ErrorReports.saveEngineMessage).
@_cdecl("RetrodexOnMessageBox")
func retrodexOnMessageBox(_ flags: Int32, _ message: UnsafePointer<CChar>?) {
  let text = message.map { String(cString: $0) } ?? ""
  var report: [String: Any] = [
    // SDL_MESSAGEBOX_ERROR = 0x10; other dialogs come from the game's own print.
    "kind": (flags & 0x10) != 0 ? "ruby" : "engine_message",
    "message": text,
  ]
  if let path = RetrodexInGameMenu.gamePath { report["game_path"] = path }
  let log = RetrodexEngineLog.tail()
  if !log.isEmpty { report["log_tail"] = String(log.suffix(8000)) }
  guard let data = try? JSONSerialization.data(withJSONObject: report),
        let json = String(data: data, encoding: .utf8) else { return }
  RetrodexReports.save(json)
  testLog("[Retrodex] error report saved: \(report["kind"] ?? "") \(text.suffix(120))")
}

/// Test output (simulator checks read the app's stdout): flushed at once.
func testLog(_ text: String) {
  print(text)
  fflush(stdout)
  NSLog("%@", text)
}
