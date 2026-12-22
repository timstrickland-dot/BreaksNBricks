import XCTest

/// Proves the app launches and its parts are wired together. Fast by design:
/// the app opens test-tiny straight away and each volley
/// resolves at once, so nothing waits for balls to fly.
@MainActor
final class SmokeTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testTheGameScreenPlaysAStageToItsEndAndRetries() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestInstantVolleys"]
        app.launch()

        let slider = app.otherElements["aim"]
        XCTAssertTrue(slider.waitForExistence(timeout: 10), "the game screen opens on test-tiny")
        XCTAssertTrue(app.staticTexts["test-tiny"].exists, "the header shows the stop's name alone")
        XCTAssertEqual(app.staticTexts["ballCount"].label, "100 balls")
        XCTAssertFalse(app.buttons["launch"].exists, "there is no Launch button")
        let linesToGo = app.staticTexts["linesToGo"]
        let before = linesToGo.label

        // Sliding off the slider and lifting launches nothing.
        let middle = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        middle.press(forDuration: 0.1, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -8)))
        XCTAssertEqual(linesToGo.label, before, "a cancelled slide doesn't launch")

        let fastForward = app.buttons["fastForward"]
        // The button is "End turn" by default, a plain
        // button with nothing to switch on. Between volleys it does nothing.
        XCTAssertTrue(fastForward.exists)
        fastForward.tap()

        // Slide and lift to launch, until the stage ends.
        let result = app.staticTexts["result"]
        var turns = 0
        while !result.exists && turns < 15 {
            middle.press(forDuration: 0.1, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.5)))
            turns += 1
            _ = result.waitForExistence(timeout: 1)
        }
        XCTAssertTrue(result.exists, "the stop ended within \(turns) turns")
        XCTAssertTrue(["test-tiny cleared", "End of the line"].contains(result.label), result.label)
        XCTAssertFalse(result.label.localizedCaseInsensitiveContains("stage"), "players never see the word stage")
        XCTAssertTrue(app.buttons["stops"].exists)

        if result.label == "End of the line" {
            app.buttons["Try again"].tap()
            XCTAssertFalse(result.waitForExistence(timeout: 1), "try again starts the stop again")
            XCTAssertEqual(linesToGo.label, before)
        } else {
            let next = app.buttons["nextStop"]
            XCTAssertEqual(next.label, "Next stop: test-triangles")
            next.tap()
            XCTAssertTrue(app.staticTexts["test-triangles"].waitForExistence(timeout: 5), "next stop opens")
        }
    }
}
