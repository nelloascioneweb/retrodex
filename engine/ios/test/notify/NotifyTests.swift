import XCTest

/// The notifications on an iPhone simulator: a notice about an error, the
/// question after it, the phone's permission, a notification that arrives with the app
/// closed and one with the app on screen. Started by run.mjs, which stands in
/// for our server and hands the notifications to the simulator.
final class NotifyTests: XCTestCase {
  let app = XCUIApplication(bundleIdentifier: "io.github.nelloascioneweb.retrodex")
  let phone = XCUIApplication(bundleIdentifier: "com.apple.springboard")
  /// The texts of the app in English (src/i18n/locales/en.json).
  var text: [String: String] = [:]

  override func setUpWithError() throws {
    continueAfterFailure = false
    text = try JSONDecoder().decode([String: String].self, from: ask("texts"))
  }

  /// A request to run.mjs.
  @discardableResult
  func ask(_ what: String) throws -> Data {
    let done = expectation(description: what)
    var answer = Data()
    var status = 0
    URLSession.shared.dataTask(with: URL(string: "http://127.0.0.1:8797/test/\(what)")!) { data, response, _ in
      answer = data ?? Data()
      status = (response as? HTTPURLResponse)?.statusCode ?? 0
      done.fulfill()
    }.resume()
    wait(for: [done], timeout: 60)
    XCTAssertEqual(status, 200, "\(what): \(String(decoding: answer, as: UTF8.self))")
    return answer
  }

  func find(_ label: String, in place: XCUIApplication? = nil, seconds: TimeInterval = 60) -> XCUIElement {
    let found = (place ?? app).descendants(matching: .any)
      .matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
    XCTAssertTrue(found.waitForExistence(timeout: seconds), "Not on the screen: \(label)\n\((place ?? app).debugDescription)")
    return found
  }

  func button(_ label: String, seconds: TimeInterval = 60) -> XCUIElement {
    let found = app.buttons[label].firstMatch
    XCTAssertTrue(found.waitForExistence(timeout: seconds), "No button: \(label)\n\(app.debugDescription)")
    return found
  }

  func picture(_ name: String) throws {
    try ask("picture/\(name)")
  }

  func testNotifications() throws {
    app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    button(text["skip"]!, seconds: 120).tap()
    button(text["gotIt"]!).tap()
    // The anonymous data waits for a yes.
    _ = button(text["help"]!)
    try picture("consent")
    find(text["privacy"]!).tap()
    let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
    XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 30), "The privacy page does not open")
    app.activate()
    button(text["help"]!).tap()

    // A notice about an error nobody wrote about: closed, the question comes in its place.
    _ = find("An-error-nobody-wrote-about")
    button(text["back"]!).tap()
    try ask("seen")
    _ = find(text["askError"]!)
    try picture("question")
    try ask("nothing-sent")
    button(text["yes"]!).tap()
    let allow = phone.buttons["Allow"].firstMatch
    XCTAssertTrue(allow.waitForExistence(timeout: 30), "The iPhone did not ask")
    try picture("permission")
    allow.tap()
    _ = find(text["on"]!)
    try picture("yes")
    button(text["ok"]!).tap()
    try ask("known")

    // Fixed, with the app closed: the tap opens the notice.
    app.terminate()
    try ask("push/The-dialogue-goes-on")
    let banner = find("Problem fixed!", in: phone, seconds: 30)
    // iOS puts a banner away after a few seconds, and a picture asked of run.mjs
    // may take longer on a slow Mac: this one is taken here, in result.xcresult.
    let shown = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shown.name = "notification"
    shown.lifetime = .keepAlways
    add(shown)
    banner.tap()
    _ = find("The-dialogue-goes-on", seconds: 90)
    try picture("notice")
    button(text["back"]!).tap()
    try ask("seen")

    // With the app on screen: the notice at once, and no banner.
    try ask("push/Seen-at-once")
    _ = find("Seen-at-once", seconds: 30)
    XCTAssertFalse(phone.staticTexts["Problem fixed!"].exists, "Notification and notice together")
    button(text["back"]!).tap()
    try ask("seen")
  }
}
