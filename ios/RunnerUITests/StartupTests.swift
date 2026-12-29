import XCTest

final class StartupTests: XCTestCase {
  func testColdLaunchToHome() {
    continueAfterFailure = false
    let app = XCUIApplication()

    // The CI simulator starts empty. The second process reads the settings
    // written during the first launch, with normal logging still enabled.
    for launch in 1...2 {
      app.launch()
      XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))
      // These controls come from distinct parts of the real Flutter tree.
      // Neither requires a successful recommendation request.
      for label in ["首页", "推荐"] {
        let control = app.descendants(matching: .any)
          .matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 45), "Missing \(label) on launch \(launch)")
        XCTAssertTrue(control.frame.intersects(app.frame), "\(label) is offscreen")
      }
      XCTAssertEqual(app.state, .runningForeground)
      print("Runner cold launch \(launch) reached Flutter home")
      app.terminate()
      XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
    }
  }
}
