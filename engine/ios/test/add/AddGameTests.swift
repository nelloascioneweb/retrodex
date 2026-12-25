import XCTest

/// "Add game" as a player uses it: the file is chosen, "Import" is in sight
/// above the tab bar, a tap on it brings the game to the Library. Started by
/// run.sh, which gives the files (the system's file picker is skipped).
final class AddGameTests: XCTestCase {
  let app = XCUIApplication(bundleIdentifier: "io.github.nelloascioneweb.retrodex")
  let env = ProcessInfo.processInfo.environment

  override func setUp() { continueAfterFailure = false }

  func picture(_ name: String) throws {
    let file = "\(env["ADD_PICTURES"]!)/\(env["ADD_NAME"]!)-\(name).png"
    try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: file))
  }

  func add(_ files: String, _ name: String) throws {
    app.launchArguments = ["-AppleLanguages", "(it)", "-AppleLocale", "it_IT"]
    app.launch()
    let library = app.tabBars.buttons["Libreria"].firstMatch
    // The guide of the first start.
    let skip = app.buttons["Salta"].firstMatch
    for _ in 0..<60 where !skip.exists && !library.isHittable { sleep(1) }
    if skip.waitForExistence(timeout: 5) { skip.tap() }

    var link = URLComponents(string: "retrodex:///add")!
    link.queryItems = [URLQueryItem(name: "dropped", value: env[files]!), URLQueryItem(name: "at", value: name)]
    app.open(link.url!)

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

  func test1Game() throws { try add("ADD_GAME", "game") }
  func test2GameAndPatch() throws { try add("ADD_GAME_PATCH", "patch") }
}
