import XCTest

/// Captures the main screens in dark mode and at an accessibility text size.
///
/// These tests exist for visual review. Only the home title and the search result
/// card are asserted; everything else is a screenshot, because layout at large text
/// can move elements around and should not fail the run by itself.
///
/// Dark mode is set with `XCUIDevice.shared.appearance`, not a launch argument. On iOS,
/// `-AppleInterfaceStyle Dark` is only a macOS global default and UIKit ignores it, so
/// the captures came out light. The device appearance is changed before launch and reset
/// to `.light` by a teardown block, so the other tests in the job stay in light mode.
final class AppearanceVisualReviewUITests: XCTestCase {
    func testDarkModeReview() {
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        XCUIDevice.shared.appearance = .dark
        let app = XCUIApplication()
        app.launch()
        captureReviewScreens(in: app, prefix: "dark")
    }

    func testLargeTextReview() {
        XCUIDevice.shared.appearance = .light
        let app = XCUIApplication()
        app.launchArguments = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        app.launch()
        captureReviewScreens(in: app, prefix: "large")
    }

    private func captureReviewScreens(in app: XCUIApplication, prefix: String) {
        XCTAssertTrue(app.staticTexts["Qual é a sua fome hoje?"].waitForExistence(timeout: 10))
        capture(app, named: "\(prefix)-01-home")

        let search = app.textFields["restaurant-search-field"].firstMatch
        _ = search.waitForExistence(timeout: 5)
        scrollUntilHittable(search, in: app)
        search.tap()
        search.typeText("313 Drink Bar\n")

        let catalogRow = app.descendants(matching: .any)
            .matching(identifier: "row-duogourmet-313-drink-bar")
            .firstMatch
        XCTAssertTrue(catalogRow.waitForExistence(timeout: 10))
        scrollUntilHittable(catalogRow, in: app)
        capture(app, named: "\(prefix)-02-home-search-results")

        catalogRow.tap()
        let recordVisit = app.buttons["record-visit"]
        _ = recordVisit.waitForExistence(timeout: 10)
        scrollUntilHittable(recordVisit, in: app)
        capture(app, named: "\(prefix)-03-restaurant-detail-actions")

        selectTab("Explorar", in: app)
        _ = app.navigationBars["Explorar"].waitForExistence(timeout: 5)
        capture(app, named: "\(prefix)-04-explore")

        selectTab("Roteiros", in: app)
        _ = app.navigationBars["Roteiros"].waitForExistence(timeout: 5)
        capture(app, named: "\(prefix)-05-routes")
    }

    /// Swipes up until `element` is hittable, so captures include content below the fold
    /// at large text sizes. Gives up after `maxSwipes` without failing the test.
    private func scrollUntilHittable(_ element: XCUIElement, in app: XCUIApplication, maxSwipes: Int = 4) {
        guard element.waitForExistence(timeout: 2) else { return }
        var swipes = 0
        while !element.isHittable && swipes < maxSwipes {
            app.swipeUp()
            swipes += 1
        }
    }

    private func selectTab(_ name: String, in app: XCUIApplication) {
        let tab = app.tabBars.buttons[name].firstMatch
        let target = tab.waitForExistence(timeout: 3) ? tab : app.buttons[name].firstMatch
        if target.waitForExistence(timeout: 2) {
            target.tap()
        }
    }

    private func capture(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
