import XCTest

/// The app touched as a player does. First "Add game": "Import" is in sight
/// above the tab bar, a tap on it brings the game to the Library; then the
/// file picker, a game's menu, Settings, the account and the buttons drawn
/// over a game. Started by run.sh, which gives the files.
final class AddGameTests: XCTestCase {
  let app = XCUIApplication(bundleIdentifier: "io.github.nelloascioneweb.retrodex")
  let env = ProcessInfo.processInfo.environment

  override func setUp() { continueAfterFailure = false }

  /// What was on the screen when a test failed: its words in one line of the
  /// log, and a picture that run.sh prints too. Read all at once: asked one by
  /// one, something that had just gone from the screen was a failure too, which
  /// came back here, and the test never ended (30/12: 30 minutes, no reason).
  private var telling = false
  override func record(_ issue: XCTIssue) {
    defer { super.record(issue) }
    if telling { return }
    telling = true
    defer { telling = false }
    print("add test: failed: \(issue.compactDescription.prefix(300))")
    let test = name.split(separator: " ").last.map { $0.filter { $0.isLetter || $0.isNumber } } ?? "test"
    try? picture("failed-\(test)")
    guard app.state == .runningForeground, let screen = try? app.snapshot() else {
      return print("add test: failed with the app \(app.state.rawValue)")
    }
    var words: [String] = []
    func read(_ element: XCUIElementSnapshot) {
      if !element.label.isEmpty { words.append(element.label.prefix(40).replacingOccurrences(of: "\n", with: " ")) }
      element.children.forEach(read)
    }
    read(screen)
    print("add test: failed with the app \(app.state.rawValue) showing: \(words.suffix(80).joined(separator: " | "))")
  }

  /// Before and after each touch Xcode waits up to a minute for the app's animations
  /// to end. At times, after a game or a page on its side, it goes on waiting for one
  /// until the app is closed, while the app answers every touch: two minutes each, and
  /// a trial ran out of its 15 (1/1 and 2/1, iPhone and iPad). Once the app is open
  /// five seconds are enough: what must be on the screen, the trials wait for by name.
  func start() {
    wait(atMost: 60)
    app.launch()
    wait(atMost: 5)
  }

  /// Xcode has no setting for it: this is the function it keeps for itself. Without
  /// it the trials work as before, only slower.
  private func wait(atMost seconds: Double) {
    let here = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
    guard let set = dlsym(here, "_XCTSetApplicationStateTimeout"), let get = dlsym(here, "_XCTApplicationStateTimeout") else {
      return print("add test: Xcode's wait for the app cannot be changed")
    }
    typealias Set = @convention(c) (Double) -> Void
    typealias Get = @convention(c) () -> Double
    unsafeBitCast(set, to: Set.self)(seconds)
    print("add test: Xcode waits for the app at most \(unsafeBitCast(get, to: Get.self)()) s")
  }

  func picture(_ name: String) throws {
    let file = "\(env["ADD_PICTURES"]!)/\(env["ADD_NAME"]!)-\(name).png"
    try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: file))
  }

  func add(_ files: String, _ name: String) throws {
    app.launchArguments = ["-AppleLanguages", "(it)", "-AppleLocale", "it_IT"]
    start()
    // The guide of the first start.
    let skip = app.buttons["Salta"].firstMatch
    for _ in 0..<60 where !skip.exists && !tab("Libreria").isHittable { sleep(1) }
    let first = skip.waitForExistence(timeout: 5)
    if first { skip.tap(); app.buttons["Ho capito"].firstMatch.tap() }
    answerConsent(first: first)

    var link = URLComponents(string: "retrodex:///add")!
    link.queryItems = [URLQueryItem(name: "dropped", value: env[files]!), URLQueryItem(name: "at", value: name)]
    wait(atMost: 60)
    app.open(link.url!)
    wait(atMost: 5)

    let button = app.buttons["Importa"].firstMatch
    let there = button.waitForExistence(timeout: 60)
    sleep(2)
    try picture(name)
    XCTAssertTrue(there, "No import button\n\(app.debugDescription)")
    let bar = app.tabBars.firstMatch
    print("add test: \(name) button \(button.frame) bar \(bar.exists ? "\(bar.frame)" : "none") window \(app.windows.firstMatch.frame)")
    XCTAssertTrue(button.isHittable, "The import button is covered")
    if bar.exists { XCTAssertFalse(button.frame.intersects(bar.frame), "The import button is behind the tab bar") }
    XCTAssertTrue(app.windows.firstMatch.frame.contains(button.frame), "The import button is off the screen")
    button.tap()
    XCTAssertTrue(button.waitForNonExistence(timeout: 60), "Still on the page")
    sleep(2)
    try picture("\(name)-done")
  }

  /// A GBA and a DS game started with the button of the Library, three times
  /// each, with a second tap while the first one opens. Until 0.2.25 the other
  /// trials started them by a command, on another thread than the button does.
  func test0Handheld() throws {
    let pad = env["ADD_NAME"]?.contains("iPad") == true
    for (files, name) in [("ADD_GBA", "StartGba"), ("ADD_DS", "StartDs")] where env[files] != nil {
      try add(files, files == "ADD_GBA" ? "gba" : "ds")
      tab("Libreria").tap()
      let game = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", name)).firstMatch
      var place1 = CGRect.zero
      for time in 1...(Int(env["ADD_TIMES"] ?? "") ?? 3) {
        reach(game, "\(name), time \(time)", scroll: true)
        // An iPad whose app did not follow it shows the Library small.
        if time == 1 { place1 = game.frame }
        XCTAssertEqual(game.frame.width, place1.width, accuracy: 1, "The Library is of another size after the game")
        // From the corner of the app: the second tap must not look for a card that is already gone.
        let place = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: game.frame.midX, dy: game.frame.midY))
        place.tap()
        if time == 2 { place.tap() }
        let menu = app.buttons["Menu"].firstMatch
        let there = menu.waitForExistence(timeout: 30)
        // An iPad is turned by hand to play and turned back after: iPadOS 26 keeps
        // an upright app small for as long as the iPad itself is on its side.
        if pad { XCUIDevice.shared.orientation = .landscapeLeft }
        sleep(3)
        try picture("\(files)-\(time)")
        let said = app.alerts.allElementsBoundByIndex.flatMap { $0.staticTexts.allElementsBoundByIndex.map(\.label) }
        print("add test: \(name) time \(time) open \(there) message \(said)")
        XCTAssertTrue(there && said.isEmpty, "\(name) does not open, time \(time): \(said)\n\(app.debugDescription)")
        menu.tap()
        let library = app.buttons["Torna alla libreria"].firstMatch
        // The menu is longer than a phone on its side: its list scrolls, and only a swipe on it does that.
        let list = app.alerts.firstMatch
        for _ in 0..<8 where !library.isHittable {
          if let shown = list.buttons.allElementsBoundByIndex.last(where: { $0.isHittable && $0.label != "Continua" }) {
            shown.press(forDuration: 0.05, thenDragTo: list.staticTexts.firstMatch)
          } else { list.swipeUp() }
        }
        try picture("\(files)-\(time)-menu")
        reach(library, "back to the Library").tap()
        for _ in 0..<30 where !tab("Libreria").exists { sleep(1) }
        XCTAssertTrue(tab("Libreria").exists, "Not back in the Library")
        if pad { XCUIDevice.shared.orientation = .portrait }
        sleep(3)
        let left = app.alerts.allElementsBoundByIndex.flatMap { $0.staticTexts.allElementsBoundByIndex.map(\.label) }
        XCTAssertTrue(left.isEmpty, "A message waited behind the game: \(left)")
      }
    }
  }

  func test1Game() throws { try add("ADD_GAME", "game") }
  func test2GameAndPatch() throws { try add("ADD_GAME_PATCH", "patch") }

  /// The keyboard on the screen even with the Mac's one attached (as WebDriverAgent does).
  func showKeyboard() {
    let set = NSSelectorFromString("setAutomaticMinimizationEnabled:")
    guard let kind = NSClassFromString("UIKeyboardImpl") as? NSObject.Type,
          let shared = kind.perform(NSSelectorFromString("sharedInstance"))?.takeUnretainedValue() as? NSObject,
          shared.responds(to: set) else { return print("add test: no keyboard setting") }
    typealias Setter = @convention(c) (NSObject, Selector, Bool) -> Void
    unsafeBitCast(shared.method(for: set), to: Setter.self)(shared, set, false)
  }

  /// A page's tab: on iPad the bar is at the top and is not a "tab bar" for the tests.
  func tab(_ name: String) -> XCUIElement {
    let below = app.tabBars.buttons[name].firstMatch
    return below.exists ? below : app.buttons[name].firstMatch
  }

  /// The options of a game, by holding its card: the small "⋯" on it is one element with the card.
  func menu(of name: String) {
    let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
    reach(card, "the card of \(name)", scroll: true).press(forDuration: 1.2)
  }

  /// The question about the anonymous data, after the guide of the first start.
  func answerConsent(first: Bool) {
    let no = app.buttons["No, grazie"].firstMatch
    // Right after the guide it always comes, on a slow simulator later than 5 s.
    if no.waitForExistence(timeout: first ? 30 : 5) { no.tap() }
  }

  /// The app on its Library, with the guide out of the way.
  func open() {
    app.launchArguments = ["-AppleLanguages", "(it)", "-AppleLocale", "it_IT"]
    start()
    let skip = app.buttons["Salta"].firstMatch
    for _ in 0..<60 where !skip.exists && !tab("Libreria").isHittable { sleep(1) }
    let first = skip.waitForExistence(timeout: 3)
    if first { skip.tap(); app.buttons["Ho capito"].firstMatch.tap() }
    answerConsent(first: first)
  }

  /// In sight and not under something else, after scrolling to it if needed.
  @discardableResult
  func reach(_ element: XCUIElement, _ what: String, scroll: Bool = false) -> XCUIElement {
    XCTAssertTrue(element.waitForExistence(timeout: 30), "Not on the screen: \(what)\n\(app.debugDescription)")
    let bar = app.tabBars.firstMatch
    // Where the bar at the bottom of the screen begins, less 20 points.
    func limit() -> CGFloat? {
      bar.exists && bar.isHittable && bar.frame.minY > app.frame.midY ? bar.frame.minY - 20 : nil
    }
    // On iOS 26 a row still under the see-through bar already counts as in
    // reach: a page that can still scroll goes on, as a player does.
    if scroll {
      for _ in 0..<12 {
        if element.isHittable, limit().map({ element.frame.minY <= $0 }) ?? true { break }
        app.swipeUp()
      }
    }
    XCTAssertTrue(element.isHittable, "Covered: \(what) \(element.frame)")
    if let limit = limit() { XCTAssertLessThanOrEqual(element.frame.minY, limit, "Behind the tab bar: \(what)") }
    print("add test: reached \(what) \(element.frame)")
    return element
  }

  /// A file of "On My iPhone", in the system's picker. A name that is the start
  /// of another one: exact. The picker of an iPad writes "DaDelta.sav", the one
  /// of an iPhone "DaDelta".
  func pick(_ name: String, exact: Bool = false) throws {
    let named = exact ? NSPredicate(format: "label == %@ OR label BEGINSWITH %@ OR label BEGINSWITH %@", name, "\(name),", "\(name).")
      : NSPredicate(format: "label CONTAINS %@", name)
    let file = app.cells.matching(named).firstMatch
    if !file.waitForExistence(timeout: 15) {
      try picture("picker")
      app.buttons.matching(NSPredicate(format: "label IN {'Sfoglia', 'Browse'}")).allElementsBoundByIndex.last?.tap()
      let phone = app.cells.matching(NSPredicate(format: "label IN {'iPad', 'iPhone'} OR label BEGINSWITH 'Su iPhone' OR label BEGINSWITH 'Su iPad' OR label BEGINSWITH 'On My' OR label CONTAINS[c] 'mio iP'")).firstMatch
      if phone.waitForExistence(timeout: 10) { phone.tap() }
    }
    try picture("picker-files")
    XCTAssertTrue(file.waitForExistence(timeout: 20), "\(name) is not in the picker\n\(app.debugDescription)")
    file.tap()
    // More than one save can be chosen: there a tap only marks the file.
    let done = app.buttons.matching(NSPredicate(format: "label IN {'Apri', 'Open'}")).firstMatch
    if file.waitForNonExistence(timeout: 3) { return }
    XCTAssertTrue(done.waitForExistence(timeout: 10), "\(name) is marked, with no way to go on")
    // On an iPhone with iOS 18 a tap on "Open" was lost once, the button there and lit (31/12):
    // as a player would, tap again, and say it.
    for time in 1...3 {
      print("add test: open \(name), tap \(time), \(done.frame) hittable \(done.isHittable)")
      done.tap()
      if done.waitForNonExistence(timeout: 8) { return }
    }
    XCTFail("\(name): 'Open' does nothing\n\(app.debugDescription)")
  }

  /// The system's file picker, from the button of the page (run.sh leaves a zip in "On My iPhone").
  func test3FilePicker() throws {
    open()
    tab("Aggiungi").tap()
    reach(app.buttons["Scegli file"].firstMatch, "choose a file").tap()
    try pick("Picked")
    reach(app.buttons["Importa"].firstMatch, "import after picking")
    try picture("picked")
  }

  /// Every action of a game's menu, and the way out of it.
  func test4GameMenu() throws {
    open()
    tab("Libreria").tap()
    menu(of: "Test")
    reach(app.buttons["Rinomina"].firstMatch, "rename")
    let delete = app.buttons["Elimina gioco"].firstMatch
    reach(app.buttons["Annulla"].firstMatch, "close the menu")
    try picture("menu")
    for _ in 0..<5 where !delete.isHittable { app.swipeUp() }
    reach(delete, "delete the game")
    app.buttons["Annulla"].firstMatch.tap()
    XCTAssertTrue(delete.waitForNonExistence(timeout: 10), "The menu stays open")
  }

  /// What a message of the app says; then it is closed.
  func message(_ what: String) throws -> String {
    let alert = app.alerts.firstMatch
    XCTAssertTrue(alert.waitForExistence(timeout: 30), "No message: \(what)\n\(app.debugDescription)")
    let said = alert.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " / ")
    print("add test: \(what): \(said)")
    try picture("saves-\(what)")
    alert.buttons.allElementsBoundByIndex.last?.tap()
    return said
  }

  /// One of the lines of a game's menu, further down than a phone shows.
  func act(_ line: String, on game: String) {
    tab("Libreria").tap()
    menu(of: game)
    reach(app.buttons[line].firstMatch, line, scroll: true).tap()
  }

  /// The save goes out to Files, then the game is deleted.
  func exportAndDelete(_ game: String) throws {
    act("Esporta salvataggi", on: game)
    let save = app.buttons.matching(NSPredicate(format: "label IN {'Salva', 'Save', 'Sposta', 'Move'}")).firstMatch
    XCTAssertTrue(save.waitForExistence(timeout: 30), "No place to export to\n\(app.debugDescription)")
    try picture("saves-export")
    save.tap()
    XCTAssertTrue(try message("export").contains("esportati"))

    act("Elimina gioco", on: game)
    let sure = app.alerts.buttons["Elimina gioco"].firstMatch
    XCTAssertTrue(sure.waitForExistence(timeout: 15), "Not asked before deleting")
    sure.tap()
    let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", game)).firstMatch
    XCTAssertTrue(card.waitForNonExistence(timeout: 30), "The game is still there")
  }

  /// A save of another emulator comes in, goes out to Files, the game is deleted
  /// and added again, and the file brings the save back (Nello, 30/12). The files
  /// are as other emulators write them; run.sh compares what is left at the end.
  /// All from the game's menu: until 0.2.27 the pickers opened from it went away
  /// with it, and no test touched those lines.
  func test10Saves() throws {
    let game = "SaveTrip"
    try add("ADD_SAVES", "saves")
    func take(_ file: String) throws -> String {
      act("Importa salvataggi", on: game)
      try pick(file, exact: true)
      return try message("import \(file)")
    }
    // The picker hides the extensions it knows: each file has a name of its own.
    XCTAssertTrue(try take("StatoRapido").contains("stato rapido"), "A save state is not explained")
    for file in ["InUnoZip", "DaDesmume", "SenzaEstensione"] {
      let said = try take(file)
      XCTAssertTrue(said.contains("✓"), "\(file) is not taken: \(said)")
    }
    try exportAndDelete(game)

    try add("ADD_SAVES", "saves-again")
    XCTAssertTrue(try take(game).contains("✓"), "The exported save is not taken back")
  }

  /// A picture of the phone becomes the cover of a game, and is taken off again.
  /// A GBA game: until 0.2.27 none of them took one on iPhone.
  func test13Cover() throws {
    let game = "SaveTrip"
    try add("ADD_SAVES", "cover")
    act("Scegli copertina dal telefono", on: game)
    let photo = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Foto' OR label BEGINSWITH 'Photo' OR identifier == 'PXGGridLayout-Info'")).firstMatch
    XCTAssertTrue(photo.waitForExistence(timeout: 30), "No picture to choose\n\(app.debugDescription)")
    try picture("cover-picker")
    // The picker is another program: on iOS 26 its pictures never count as in reach.
    photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    sleep(3)
    XCTAssertFalse(app.alerts.firstMatch.exists, "The picture is refused")
    try picture("cover-chosen")
    act("Togli copertina scelta", on: game)
    sleep(2)
    XCTAssertFalse(app.alerts.firstMatch.exists, "The cover is not taken off")
  }

  /// A player's own save into a real game (save_import.sh).
  func test11RealSave() throws {
    guard let game = env["ADD_REAL_GAME"], let file = env["ADD_REAL_FILE"] else { return }
    open()
    act("Importa salvataggi", on: game)
    try pick(file)
    XCTAssertTrue(try message("real").contains("✓"), "The save is not taken")
  }

  /// The first half of the same trip with a real game (save_import.sh trip).
  func test12TripOut() throws {
    guard let game = env["ADD_REAL_GAME"], env["ADD_REAL_FILE"] == nil else { return }
    open()
    try exportAndDelete(game)
  }

  /// Settings down to its last line, and the page of the account.
  func test5Settings() throws {
    open()
    tab("Impostazioni").tap()
    try picture("settings")
    let account = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Account'")).firstMatch
    if account.waitForExistence(timeout: 10) {
      reach(account, "account").tap()
      reach(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Google'")).firstMatch, "sign in with Google")
      reach(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Apple'")).firstMatch, "sign in with Apple")
      try picture("account")
      reach(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Indietro'")).firstMatch, "back").tap()
    } else { print("add test: no account in this build") }
    reach(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Rivedi la guida'")).firstMatch, "guide", scroll: true)
    reach(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Per esperti'")).firstMatch, "for experts", scroll: true)
    for _ in 0..<15 { app.swipeUp(velocity: .fast) }
    sleep(1)
    try picture("settings-end")
  }

  /// The buttons drawn over a game, with real touches. The game writes down
  /// the keys it gets (touch_game.rb) and run.sh reads them.
  func test6Pad() throws {
    try add("ADD_TOUCH", "touch")
    tab("Libreria").tap()
    let game = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Touch Test'")).firstMatch
    reach(game, "the game", scroll: true).tap()
    let menu = app.buttons["Menu"].firstMatch
    XCTAssertTrue(menu.waitForExistence(timeout: 90), "The game has no buttons\n\(app.debugDescription)")
    // Games are played on their side. Upright, the simulator of iPadOS 26 cuts
    // them off at the right, buttons included; a real iPad (26.6.2) does not.
    XCUIDevice.shared.orientation = .landscapeLeft
    sleep(4)
    try picture("pad")
    guard let keys = try padKeys() else {
      return XCTFail("The buttons of the pad are not there\n\(app.debugDescription)")
    }
    let origin = app.coordinate(withNormalizedOffset: .zero)
    func press(_ r: CGRect, _ x: CGFloat, _ y: CGFloat) {
      origin.withOffset(CGVector(dx: r.minX + r.width * x, dy: r.minY + r.height * y)).press(forDuration: 0.3)
    }
    let pad = keys[0]
    for (x, y) in [(0.5, 0.15), (0.5, 0.85), (0.15, 0.5), (0.85, 0.5)] { press(pad, x, y) }
    for r in keys[1..<9] { press(r, 0.5, 0.5) }
    // 1x, under START: 2x, 3x and 1x again (speeds.txt, read by run.sh).
    guard keys.count == 10 else { return XCTFail("Not ten buttons, with the speed's: \(keys)") }
    XCTAssertTrue(app.frame.contains(keys[9]), "The speed button is off the screen")
    for n in 1...3 {
      press(keys[9], 0.5, 0.5)
      sleep(2)
      if n == 2 { try picture("speed-3x") }
    }
    print("add test: pad \(keys) window \(app.frame)")
    menu.tap()
    // On a small iPhone the menu, on the left, is longer than the screen.
    let close = app.buttons["Chiudi"].firstMatch, library = app.buttons["Torna alla libreria"].firstMatch
    func drag(_ from: CGFloat, _ to: CGFloat) {
      let x = library.frame.midX
      origin.withOffset(CGVector(dx: x, dy: app.frame.height * from)).press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: x, dy: app.frame.height * to)))
    }
    reach(app.buttons["Segnala un problema"].firstMatch, "report from the game")
    try picture("game-menu")
    for _ in 0..<5 where !close.isHittable { drag(0.8, 0.3) }
    reach(close, "close the game's menu")
    for _ in 0..<5 where !library.isHittable { drag(0.3, 0.8) }
    reach(library, "back to the Library").tap()
    XCUIDevice.shared.orientation = .portrait
    for _ in 0..<60 where !tab("Libreria").exists { sleep(1) }
    XCTAssertTrue(tab("Libreria").exists, "Not back in the Library")
    sleep(2)
    try picture("back")
  }

  /// A game that asks for a name: the phone's keyboard opens by itself, its
  /// letters reach the game (typed.txt, read by run.sh) and A closes it.
  func test7Keyboard() throws {
    showKeyboard()
    try add("ADD_TYPE", "type")
    tab("Libreria").tap()
    // First in a page of the app: does this simulator show a keyboard at all?
    menu(of: "Type Test")
    reach(app.buttons["Rinomina"].firstMatch, "rename").tap()
    let field = app.textFields.firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 15), "No field for the name\n\(app.debugDescription)")
    if !app.keyboards.firstMatch.waitForExistence(timeout: 8) { field.tap() }
    let works = app.keyboards.firstMatch.waitForExistence(timeout: 8)
    try picture("keyboard-app")
    XCTAssertTrue(works, "This simulator shows no keyboard: the test says nothing about games")
    print("add test: keyboard in the app \(app.keyboards.firstMatch.frame)")
    // The same taps in a field of iOS itself: what is wrong here too is not the game's.
    for letter in ["c", "i", "a", "o"] { app.keyboards.firstMatch.keys[letter].firstMatch.tap() }
    print("add test: typed in the app '\(field.value ?? "")'")
    app.buttons["Annulla"].firstMatch.tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "The keyboard of the app stays")
    let game = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Type Test'")).firstMatch
    reach(game, "the game", scroll: true).tap()
    // On its side, as games are played. An iPad with iPadOS 26 held upright shows
    // the game cut off, with or without a keyboard: a fault of its own.
    XCUIDevice.shared.orientation = .landscapeLeft
    XCTAssertTrue(app.buttons["Menu"].firstMatch.waitForExistence(timeout: 90), "The game has no buttons\n\(app.debugDescription)")
    let keyboard = app.keyboards.firstMatch
    for time in 1...3 {
      let there = keyboard.waitForExistence(timeout: 30)
      sleep(2)
      XCTAssertEqual(app.state, .runningForeground, "The app closed with the keyboard, time \(time)")
      try picture("keyboard-\(time)")
      XCTAssertTrue(there, "The keyboard does not open, time \(time)")
      print("add test: keyboard \(time) \(keyboard.frame) window \(app.frame)")
      XCTAssertTrue(app.frame.contains(CGPoint(x: keyboard.frame.midX, y: keyboard.frame.midY)) && keyboard.frame.height > 100, "The keyboard is off the screen")
      // A new simulator explains sliding over the keys first.
      let tip = app.buttons.matching(NSPredicate(format: "label IN {'Continue', 'Continua'}")).firstMatch
      if tip.exists { tip.tap() }
      for letter in ["c", "i", "a", "o"] {
        let key = keyboard.keys[letter].firstMatch
        print("add test: key \(letter) \(key.frame)")
        key.tap()
      }
      try picture("typed-\(time)")
      XCTAssertEqual(app.state, .runningForeground, "The app closed while typing, time \(time)")
      // The game takes the name when nothing more comes, and closes the keyboard.
      XCTAssertTrue(keyboard.waitForNonExistence(timeout: 40), "The keyboard stays open, time \(time)")
      sleep(1)
      if time == 1 { try picture("keyboard-closed") }
    }
  }

  /// "Game screen" in the Settings: games with the phone upright, or on its side as always.
  func choose(upright: Bool) {
    tab("Impostazioni").tap()
    let row = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", upright ? "Verticale" : "Orizzontale")).firstMatch
    reach(row, "games \(upright ? "upright" : "on their side")", scroll: true).tap()
    sleep(1)
    tab("Libreria").tap()
  }

  /// A game with the phone upright, the choice of the Settings: it stands, its
  /// buttons are below and reach the game with real touches (touches.txt and
  /// speeds.txt, read by run.sh), turning the phone changes nothing, the
  /// picture moves in "Button and screen layout" and goes back.
  func test8UprightPad() throws {
    // Held upright, as who plays this way holds it: the game before left the
    // simulator on its side, and iPadOS 26 then shows an upright app small in
    // the middle, where the places of the buttons are not the ones it tells.
    XCUIDevice.shared.orientation = .portrait
    sleep(2)
    try add("ADD_UPRIGHT_TOUCH", "upright")
    choose(upright: true)
    try picture("upright-settings")
    let game = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Upright Touch'")).firstMatch
    reach(game, "the game", scroll: true).tap()
    let menu = app.buttons["Menu"].firstMatch
    XCTAssertTrue(menu.waitForExistence(timeout: 90), "The game has no buttons\n\(app.debugDescription)")
    sleep(4)
    try picture("upright-pad")
    XCTAssertGreaterThan(app.frame.height, app.frame.width, "The game is not upright")
    guard let keys = try padKeys(), keys.count == 10 else {
      return XCTFail("Not ten buttons over the game\n\(app.debugDescription)")
    }
    print("add test: upright pad \(keys) window \(app.frame)")
    let origin = app.coordinate(withNormalizedOffset: .zero)
    func press(_ r: CGRect, _ x: CGFloat, _ y: CGFloat) {
      origin.withOffset(CGVector(dx: r.minX + r.width * x, dy: r.minY + r.height * y)).press(forDuration: 0.3)
    }
    // All of them in the lower half, under the picture.
    for r in keys { XCTAssertGreaterThan(r.minY, app.frame.midY - 1, "A button is over the picture: \(r)") }
    // 1x is the long one in the middle; the others in any order.
    guard let speed = keys.dropFirst().first(where: { abs($0.midX - app.frame.midX) < 4 && $0.width > $0.height * 1.3 }) else {
      return XCTFail("No speed button in the middle: \(keys)")
    }
    for (x, y) in [(0.5, 0.15), (0.5, 0.85), (0.15, 0.5), (0.85, 0.5)] { press(keys[0], x, y) }
    for r in keys.dropFirst() where r != speed { press(r, 0.5, 0.5) }
    for n in 1...3 {
      press(speed, 0.5, 0.5)
      sleep(2)
      if n == 2 { try picture("upright-3x") }
    }
    // The phone on its side: an upright game stays as it is.
    XCUIDevice.shared.orientation = .landscapeLeft
    sleep(4)
    try picture("upright-turned")
    print("add test: upright turned window \(app.frame) buttons \(try padKeys() ?? [])")
    XCTAssertGreaterThan(app.frame.height, app.frame.width, "The game turned with the phone")
    XCTAssertEqual(try padKeys(), keys, "The buttons moved when the phone was turned")
    XCUIDevice.shared.orientation = .portrait
    sleep(3)
    // The picture, moved down and saved.
    menu.tap()
    reach(app.buttons["Posizione tasti e schermo"].firstMatch, "button and screen layout", scroll: false).tap()
    reach(app.buttons["Schermo"].firstMatch, "the page of the picture")
    reach(app.buttons["Tasti"].firstMatch, "the page of the buttons")
    try picture("upright-layout")
    let top = app.frame.height * 0.35
    origin.withOffset(CGVector(dx: app.frame.midX, dy: top)).press(forDuration: 0.2, thenDragTo: origin.withOffset(CGVector(dx: app.frame.midX, dy: top + 70)))
    sleep(1)
    try picture("upright-moved")
    reach(app.buttons["Salva"].firstMatch, "save").tap()
    sleep(2)
    try picture("upright-saved")
    menu.tap()
    // There only once something was moved.
    reach(app.buttons["Ripristina tasti e schermo"].firstMatch, "restore buttons and screen").tap()
    reach(app.alerts.buttons["Ripristina"].firstMatch, "restore").tap()
    sleep(1)
    menu.tap()
    XCTAssertFalse(app.buttons["Ripristina tasti e schermo"].firstMatch.isHittable, "Still something to restore")
    reach(app.buttons["Torna alla libreria"].firstMatch, "back to the Library").tap()
    for _ in 0..<60 where !tab("Libreria").exists { sleep(1) }
    XCTAssertTrue(tab("Libreria").exists, "Not back in the Library")
    choose(upright: false)
  }

  /// "Posizione tasti e schermo" from the Settings, where no game runs: the
  /// button under the choice of the games' screen, the three kinds of games,
  /// the page over a sample picture and the way back to the Settings.
  func test9PadSetup() throws {
    XCUIDevice.shared.orientation = .portrait
    sleep(2)
    open()
    let phone = UIDevice.current.userInterfaceIdiom == .phone
    let save = app.buttons["Salva"].firstMatch
    func page(_ games: String) {
      tab("Impostazioni").tap()
      let button = app.buttons.matching(NSPredicate(format: "label == 'Posizione tasti e schermo'")).firstMatch
      reach(button, "button and screen layout, in the Settings", scroll: true).tap()
      reach(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", games)).firstMatch, games, scroll: true).tap()
      if !save.waitForExistence(timeout: 30) {
        // What is there in its place: the log keeps one line of a failure.
        try? picture("setup-missing")
        print("add test: no page for \(games), buttons: \(app.buttons.allElementsBoundByIndex.prefix(30).map { $0.label })")
      }
      XCTAssertTrue(save.exists, "The page did not open for \(games)")
      sleep(2)
    }
    func leave(_ games: String) {
      XCTAssertTrue(save.waitForNonExistence(timeout: 20), "The page stays open for \(games)")
      for _ in 0..<20 where !tab("Impostazioni").isHittable { sleep(1) }
      XCTAssertTrue(tab("Impostazioni").isHittable, "Not back in the Settings after \(games)\n\(app.debugDescription)")
    }

    // On its side, as the games are played unless the player chose otherwise: only the buttons.
    page("Giochi RPG")
    // An iPad is turned by hand for it and turned back after, as in test0Handheld: left
    // upright, iPadOS 26 keeps the app small and, at times, never at rest: every touch
    // then waited two minutes, and the trial ran out of time.
    if !phone { XCUIDevice.shared.orientation = .landscapeLeft; sleep(2) }
    try picture("setup-rpg")
    print("add test: setup rpg window \(app.frame)")
    if phone { XCTAssertGreaterThan(app.frame.width, app.frame.height, "The page of the RPG games is not on its side") }
    XCTAssertFalse(app.buttons["Schermo"].firstMatch.exists, "A page for the picture with the phone on its side")
    reach(app.buttons["Esci"].firstMatch, "exit").tap()
    if !phone { XCUIDevice.shared.orientation = .portrait; sleep(2) }
    leave("Giochi RPG")

    // Upright: the picture has its page, it moves and is saved.
    choose(upright: true)
    page("Giochi GBA")
    print("add test: setup gba window \(app.frame)")
    XCTAssertGreaterThan(app.frame.height, app.frame.width, "The page of the GBA games is not upright")
    reach(app.buttons["Schermo"].firstMatch, "the page of the picture")
    reach(app.buttons["Tasti"].firstMatch, "the page of the buttons")
    try picture("setup-gba")
    let origin = app.coordinate(withNormalizedOffset: .zero)
    let top = app.frame.height * 0.3
    origin.withOffset(CGVector(dx: app.frame.midX, dy: top)).press(forDuration: 0.2, thenDragTo: origin.withOffset(CGVector(dx: app.frame.midX, dy: top + 70)))
    sleep(1)
    try picture("setup-gba-moved")
    reach(save, "save").tap()
    leave("Giochi GBA")
    page("Giochi RPG")
    XCTAssertGreaterThan(app.frame.height, app.frame.width, "The page of the RPG games is not upright")
    reach(app.buttons["Schermo"].firstMatch, "the page of the picture, RPG")
    try picture("setup-rpg-upright")
    reach(app.buttons["Esci"].firstMatch, "exit").tap()
    leave("Giochi RPG")

    // A DS game turns with the phone whatever was chosen: so does its page, and it stays open.
    page("Giochi DS")
    reach(app.buttons["Schermi"].firstMatch, "the page of the screens")
    try picture("setup-ds")
    XCUIDevice.shared.orientation = .landscapeLeft
    sleep(4)
    try picture("setup-ds-turned")
    print("add test: setup ds turned window \(app.frame)")
    if phone { XCTAssertGreaterThan(app.frame.width, app.frame.height, "The page of the DS games did not turn with the phone") }
    reach(app.buttons["Schermi"].firstMatch, "the page of the screens, turned")
    XCUIDevice.shared.orientation = .portrait
    sleep(4)
    XCTAssertGreaterThan(app.frame.height, app.frame.width, "The page of the DS games did not turn back")
    reach(app.buttons["Esci"].firstMatch, "exit").tap()
    leave("Giochi DS")
    choose(upright: false)
  }

  /// Typing a name with the phone upright: the keyboard opens under the
  /// picture, its letters reach the game (typed.txt) and it closes, three times.
  func test9UprightKeyboard() throws {
    // Held upright, as who plays this way holds it: the game before left the
    // simulator on its side, and iPadOS 26 then shows an upright app small in
    // the middle, where the places of the buttons are not the ones it tells.
    XCUIDevice.shared.orientation = .portrait
    sleep(2)
    showKeyboard()
    try add("ADD_UPRIGHT_TYPE", "upright-type")
    choose(upright: true)
    let game = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Upright Type'")).firstMatch
    reach(game, "the game", scroll: true).tap()
    XCTAssertTrue(app.buttons["Menu"].firstMatch.waitForExistence(timeout: 90), "The game has no buttons\n\(app.debugDescription)")
    let keyboard = app.keyboards.firstMatch
    for time in 1...3 {
      let there = keyboard.waitForExistence(timeout: 30)
      sleep(2)
      XCTAssertEqual(app.state, .runningForeground, "The app closed with the keyboard, time \(time)")
      try picture("upright-keyboard-\(time)")
      XCTAssertTrue(there, "The keyboard does not open, time \(time)")
      XCTAssertGreaterThan(app.frame.height, app.frame.width, "The game is not upright")
      print("add test: upright keyboard \(time) \(keyboard.frame) window \(app.frame)")
      let tip = app.buttons.matching(NSPredicate(format: "label IN {'Continue', 'Continua'}")).firstMatch
      if tip.exists { tip.tap() }
      for letter in ["c", "i", "a", "o"] { keyboard.keys[letter].firstMatch.tap() }
      try picture("upright-typed-\(time)")
      XCTAssertEqual(app.state, .runningForeground, "The app closed while typing, time \(time)")
      XCTAssertTrue(keyboard.waitForNonExistence(timeout: 40), "The keyboard stays open, time \(time)")
      sleep(1)
    }
    // The game ends by itself after the third name.
    for _ in 0..<60 where !tab("Libreria").exists { sleep(1) }
    XCTAssertTrue(tab("Libreria").exists, "Not back in the Library")
    choose(upright: false)
  }

  /// How many lines a game has written in this file, next to its saves.
  func words(_ file: String) -> Int {
    let saves = URL(fileURLWithPath: env["ADD_SAID"]!)
    let all = FileManager.default.enumerator(at: saves, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
    guard let found = all.first(where: { $0.lastPathComponent == file }), let text = try? String(contentsOf: found, encoding: .utf8) else { return 0 }
    return text.split(separator: "\n").count
  }

  /// Long words typed fast, with the keyboard opened twelve times: no letter is
  /// lost (fast.txt, read by run.sh). Half of the times typing starts at once.
  func test9Fast() throws {
    showKeyboard()
    try add("ADD_FAST", "fast")
    wait(atMost: 60)
    app.terminate()
    wait(atMost: 5)
    app.launchEnvironment["RETRODEX_TEST_TYPING"] = "1"
    start()
    XCTAssertTrue(tab("Libreria").waitForExistence(timeout: 60), "No Library")
    tab("Libreria").tap()
    let game = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Fast Test'")).firstMatch
    reach(game, "the game", scroll: true).tap()
    XCUIDevice.shared.orientation = .landscapeLeft
    XCTAssertTrue(app.buttons["Menu"].firstMatch.waitForExistence(timeout: 90), "The game has no buttons\n\(app.debugDescription)")
    let keyboard = app.keyboards.firstMatch
    var places: [Character: XCUICoordinate] = [:]
    for time in 1...12 {
      XCTAssertTrue(keyboard.waitForExistence(timeout: 30), "The keyboard does not open, time \(time)")
      if time == 1 {
        sleep(3)
        let tip = app.buttons.matching(NSPredicate(format: "label IN {'Continue', 'Continua'}")).firstMatch
        if tip.exists { tip.tap() }
        let origin = app.coordinate(withNormalizedOffset: .zero)
        for letter in "caprioletsd" {
          let f = keyboard.keys[String(letter)].firstMatch.frame
          places[letter] = origin.withOffset(CGVector(dx: f.midX, dy: f.midY))
        }
      } else if time % 2 == 0 {
        sleep(2)
      }
      for letter in "caprioletasdorata" { places[letter]!.tap() }
      XCTAssertEqual(app.state, .runningForeground, "The app closed while typing, time \(time)")
      // The game writes the word, closes the keyboard and soon asks for the next
      // one: on a slow Mac that is too short to be sure to see it closed.
      let end = Date() + 180
      while words("fast.txt") < time, Date() < end { usleep(200_000) }
      XCTAssertGreaterThanOrEqual(words("fast.txt"), time, "The game did not get the word, time \(time)")
      _ = keyboard.waitForNonExistence(timeout: 3)
    }
  }

  /// The buttons over a game: the d-pad, the eight others in any order, then
  /// the speed's where the game has it. They have no names for accessibility,
  /// and how the system nests or sorts them is its own business: they are known
  /// by their shape.
  func padKeys() throws -> [CGRect]? {
    let window = app.frame
    var found: [CGRect] = []
    func look(_ node: XCUIElementSnapshot) {
      let f = node.frame
      if node.children.isEmpty, node.label.isEmpty, f.width > 10, f.height > 10,
         f.width < window.width / 3, f.height < window.height / 1.5, window.contains(f), !found.contains(f) { found.append(f) }
      node.children.forEach(look)
    }
    look(try app.snapshot())
    print("add test: shapes over the game \(found)")
    guard found.count >= 9, let pad = found.filter({ abs($0.width - $0.height) < 2 }).max(by: { $0.width < $1.width }) else {
      // One line each, for the log of run.sh.
      for line in app.debugDescription.split(separator: "\n").prefix(80) { print("add test: tree \(line)") }
      return nil
    }
    var rest = found.filter { $0 != pad }
    // R, START and 1x are the long ones on the right: 1x is the lowest.
    let right = rest.filter { $0.width > $0.height * 1.3 && $0.midX > window.midX }.sorted { $0.minY < $1.minY }
    if right.count == 3 { rest = rest.filter { $0 != right[2] } + [right[2]] }
    return [pad] + rest
  }
}
