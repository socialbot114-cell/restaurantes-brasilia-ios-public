import XCTest

/// Captures the main screens in dark mode and at an accessibility text size.
///
/// These tests exist for visual review. Only the home title and the search result
/// card are asserted; everything else is a screenshot, because layout at large text
/// can move elements around and should not fail the run by itself.
///
/// Dark and light mode are requested with the launch argument `-ui-test-appearance`,
/// which the app reads only in DEBUG builds (see `Sources/ExampleAppApp.swift`).
/// Neither the system launch argument for interface style nor the XCUITest device
/// appearance changed the captures on the CI simulator, which came out light in every
/// run. Without the argument the app follows the system, so other tests are not affected.
final class AppearanceVisualReviewUITests: XCTestCase {
    func testDarkModeReview() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-appearance", "dark"]
        app.launch()
        captureReviewScreens(in: app, prefix: "dark")
    }

    func testLargeTextReview() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-ui-test-appearance", "light",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL",
        ]
        app.launch()
        captureReviewScreens(in: app, prefix: "large")
    }

    func testMapReview() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-appearance", "light"]
        app.launch()

        selectTab("Explorar", in: app)
        _ = app.navigationBars["Explorar"].waitForExistence(timeout: 5)

        let openMap = app.buttons["explore-open-map"]
        if openMap.waitForExistence(timeout: 5) {
            openMap.tap()
        }

        let mapElement = app.descendants(matching: .any)
            .matching(identifier: "general-map")
            .firstMatch
        XCTAssertTrue(mapElement.waitForExistence(timeout: 15))
        // Give pins and map tiles time to render before the first capture.
        Thread.sleep(forTimeInterval: 3)
        capture(app, named: "map-01-general")

        let locateMore = app.buttons["map-locate-more"]
        if locateMore.waitForExistence(timeout: 3) {
            locateMore.tap()
        }
        // Depends on network, so the result is captured but not asserted.
        Thread.sleep(forTimeInterval: 10)
        capture(app, named: "map-02-after-locate-more")
    }

    private func captureReviewScreens(in app: XCUIApplication, prefix: String) {
        XCTAssertTrue(app.staticTexts["Qual é a sua fome hoje?"].waitForExistence(timeout: 10))
        capture(app, named: "\(prefix)-01-home")

        let search = app.textFields["restaurant-search-field"].firstMatch
        _ = search.waitForExistence(timeout: 5)
        scrollUntilHittable(search, in: app)
        typeIntoSearch(search, "313 Drink Bar\n", in: app)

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

    /// Toca o campo e espera o teclado; se o foco falhar (simulador lento), toca de novo antes de digitar.
    private func typeIntoSearch(_ field: XCUIElement, _ text: String, in app: XCUIApplication) {
        field.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 4) {
            field.tap()
            _ = app.keyboards.firstMatch.waitForExistence(timeout: 6)
        }
        field.typeText(text)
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
