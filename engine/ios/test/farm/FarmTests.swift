import XCTest

/// Runs our own heavy test game (stress_game.rb) on a real iPhone of a device
/// farm and takes pictures of the speeds that it shows. GAME is replaced with
/// the zipped game in base64: nothing else can be put on that iPhone.
final class FarmTests: XCTestCase {
  func testSpeed() {
    let app = XCUIApplication(bundleIdentifier: "io.github.nelloascioneweb.retrodex")
    app.launchArguments = ["-AppleLanguages", "(it)", "-AppleLocale", "it_IT"]
    app.launchEnvironment = ["RETRODEX_IMPORT_ZIP": "data:GAME", "RETRODEX_AUTOPLAY": "@imported"]
    app.launch()
    // The single calls, then five parts of 12 seconds, twice, after the import.
    for minute in 1...7 {
      sleep(30)
      let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      picture.name = "speed-\(minute)"
      picture.lifetime = .keepAlways
      add(picture)
      XCTAssertEqual(app.state, .runningForeground, "The app closed")
    }
  }
}
