import XCTest

final class RestaurantesBrasiliaUITests: XCTestCase {
    func testLaunch() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["Qual é a sua fome hoje?"].waitForExistence(timeout: 10))
        capture(app, named: "restaurantes-home")

        let firstCard = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'hero-'")).firstMatch
        XCTAssertTrue(firstCard.waitForExistence(timeout: 5))
        firstCard.tap()
        XCTAssertTrue(app.buttons["record-visit"].waitForExistence(timeout: 5))
        capture(app, named: "restaurantes-detalhe")
        tap(app.buttons["record-visit"], until: app.buttons["save-visit"])
        app.buttons["save-visit"].tap()
        XCTAssertTrue(app.staticTexts["Meu diário"].waitForExistence(timeout: 5))
        capture(app, named: "restaurantes-diario")
        app.navigationBars.buttons.firstMatch.tap()

        let search = app.textFields["restaurant-search-field"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        typeIntoSearch(search, "Verona\n", in: app)
        let verona = app.descendants(matching: .any)
            .matching(identifier: "row-duogourmet-verona-ristorante")
            .firstMatch
        XCTAssertTrue(verona.waitForExistence(timeout: 5))
        capture(app, named: "restaurantes-verona-busca")

        tapTab(app, "Explorar")
        XCTAssertTrue(app.navigationBars["Explorar"].waitForExistence(timeout: 5))
        capture(app, named: "restaurantes-explore")

        let add = app.buttons["Adicionar aos favoritos"].firstMatch
        if add.waitForExistence(timeout: 3) {
            add.tap()
        }
        tapTab(app, "Salvos")
        XCTAssertTrue(app.navigationBars["Salvos"].waitForExistence(timeout: 5))
        capture(app, named: "restaurantes-favoritos")

        tapTab(app, "Roteiros")
        XCTAssertTrue(app.navigationBars["Roteiros"].waitForExistence(timeout: 5))
        capture(app, named: "restaurantes-roteiros-vazio")

        let createRoute = app.buttons["create-route-empty"].waitForExistence(timeout: 2)
            ? app.buttons["create-route-empty"]
            : app.buttons["create-route"]
        XCTAssertTrue(createRoute.waitForExistence(timeout: 5))
        let routeName = app.textFields["route-name-field"]
        tap(createRoute, until: routeName)
        routeName.tap()
        routeName.typeText("Sábado")
        app.buttons["save-route"].tap()

        let routeLink = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'route-'" )).firstMatch
        XCTAssertTrue(routeLink.waitForExistence(timeout: 5))
        routeLink.tap()
        app.buttons["add-restaurants"].tap()
        let addRows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'add-restaurant-'" ))
        let firstRestaurant = addRows.firstMatch
        XCTAssertTrue(firstRestaurant.waitForExistence(timeout: 5))
        for index in 0..<4 {
            let row = addRows.element(boundBy: index)
            if row.waitForExistence(timeout: 3) {
                row.tap()
            }
        }
        XCTAssertEqual(firstRestaurant.value as? String, "Selecionado")
        capture(app, named: "restaurantes-lugar-selecionado")
        app.buttons["done-adding-restaurants"].tap()
        let plannedRestaurant = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'route-restaurant-'"))
            .firstMatch
        XCTAssertTrue(plannedRestaurant.waitForExistence(timeout: 5))
        capture(app, named: "restaurantes-roteiro-planejado")

    }

    func testDiningExperienceFlows() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["Qual é a sua fome hoje?"].waitForExistence(timeout: 10))

        // Surpreenda-me abre a ficha de um restaurante sorteado.
        let surprise = app.buttons["surprise-me"]
        XCTAssertTrue(surprise.waitForExistence(timeout: 5))
        if !surprise.isHittable { app.swipeUp() }
        surprise.tap()
        XCTAssertTrue(app.buttons["record-visit"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["share-restaurant"].waitForExistence(timeout: 5))
        capture(app, named: "restaurantes-surpreenda-me")

        // Registrar visita faz o lugar aparecer em Salvos > Visitados.
        app.buttons["record-visit"].tap()
        XCTAssertTrue(app.buttons["save-visit"].waitForExistence(timeout: 5))
        app.buttons["save-visit"].tap()
        XCTAssertTrue(app.staticTexts["Meu diário"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()

        recordVisit(app, searching: "Verona", rowID: "duogourmet-verona-ristorante")
        recordVisit(app, searching: "Farol", rowID: "duogourmet-ourico-restaurante-farol")

        tapTab(app, "Salvos")
        XCTAssertTrue(app.navigationBars["Salvos"].waitForExistence(timeout: 5))
        let visitedSegment = app.buttons["Visitados"]
        XCTAssertTrue(visitedSegment.waitForExistence(timeout: 5))
        visitedSegment.tap()
        let visitedRow = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'visited-'"))
            .firstMatch
        XCTAssertTrue(visitedRow.waitForExistence(timeout: 5))
        capture(app, named: "restaurantes-visitados")

        // Criar e renomear um roteiro.
        tapTab(app, "Roteiros")
        XCTAssertTrue(app.navigationBars["Roteiros"].waitForExistence(timeout: 5))
        let createRoute = app.buttons["create-route-empty"].waitForExistence(timeout: 2)
            ? app.buttons["create-route-empty"]
            : app.buttons["create-route"]
        XCTAssertTrue(createRoute.waitForExistence(timeout: 5))
        let routeName = app.textFields["route-name-field"]
        tap(createRoute, until: routeName)
        routeName.tap()
        routeName.typeText("Roteiro teste")
        app.buttons["save-route"].tap()

        let createdRoute = app.staticTexts["Roteiro teste"].firstMatch
        XCTAssertTrue(createdRoute.waitForExistence(timeout: 5))
        createdRoute.tap()
        let menu = app.buttons["route-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        let rename = app.buttons["rename-route"]
        tap(menu, until: rename)
        let renameField = app.textFields["route-name-field"]
        tap(rename, until: renameField)
        XCTAssertEqual(renameField.value as? String, "Roteiro teste")
        renameField.tap()
        renameField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 20) + "Roteiro renomeado")
        app.buttons["save-route"].tap()
        XCTAssertTrue(app.navigationBars["Roteiro renomeado"].waitForExistence(timeout: 5))
        capture(app, named: "restaurantes-roteiro-renomeado")
    }

    func testGeneralMapOpensFromExplore() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["Qual é a sua fome hoje?"].waitForExistence(timeout: 10))

        tapTab(app, "Explorar")
        XCTAssertTrue(app.navigationBars["Explorar"].waitForExistence(timeout: 5))

        let openMap = app.buttons["explore-open-map"]
        XCTAssertTrue(openMap.waitForExistence(timeout: 5))

        // SwiftUI Map expõe XCUIElementType.map; a busca em descendants cobre qualquer tipo.
        let generalMap = app.descendants(matching: .any).matching(identifier: "general-map").firstMatch
        tap(openMap, until: generalMap, timeout: 20)
        Thread.sleep(forTimeInterval: 4)
        capture(app, named: "restaurantes-mapa")

        let close = app.buttons["map-close"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        XCTAssertTrue(generalMap.waitForNonExistence(timeout: 15))
        XCTAssertTrue(app.buttons["explore-open-map"].waitForExistence(timeout: 15))
    }

    /// Taps `element` and waits for `expected`; retries once because slow
    /// CI simulators (notably iPad) sometimes drop the first tap.
    private func tap(_ element: XCUIElement, until expected: XCUIElement, timeout: TimeInterval = 15, file: StaticString = #filePath, line: UInt = #line) {
        element.tap()
        if expected.waitForExistence(timeout: timeout) { return }
        if element.exists && element.isHittable { element.tap() }
        XCTAssertTrue(expected.waitForExistence(timeout: timeout), "\(expected) did not appear", file: file, line: line)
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

    /// Registra uma visita num restaurante achado pela busca da Início (usado para deixar as capturas mais cheias).
    private func recordVisit(_ app: XCUIApplication, searching term: String, rowID: String) {
        let search = app.textFields["restaurant-search-field"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        typeIntoSearch(search, String(repeating: XCUIKeyboardKey.delete.rawValue, count: 30) + term + "\n", in: app)
        let row = app.descendants(matching: .any).matching(identifier: "row-\(rowID)").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.tap()
        XCTAssertTrue(app.buttons["record-visit"].waitForExistence(timeout: 5))
        app.buttons["record-visit"].tap()
        XCTAssertTrue(app.buttons["save-visit"].waitForExistence(timeout: 5))
        app.buttons["save-visit"].tap()
        XCTAssertTrue(app.staticTexts["Meu diário"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
    }

    private func tapTab(_ app: XCUIApplication, _ name: String) {
        let tabBarButton = app.tabBars.buttons[name]
        if tabBarButton.waitForExistence(timeout: 2) {
            tabBarButton.tap()
            return
        }
        let button = app.buttons[name].firstMatch
        if button.waitForExistence(timeout: 3) {
            button.tap()
        }
    }

    private func capture(_ app: XCUIApplication, named name: String) {
        dismissSystemBanner()
        Thread.sleep(forTimeInterval: 0.75)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Some simulator boots show a system banner (e.g. "Ready for Apple Intelligence") over the app; swipe it away so it doesn't end up in screenshots.
    private func dismissSystemBanner() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let banner = springboard.otherElements["Notification"].firstMatch
        let shortLook = springboard.otherElements["NotificationShortLookView"].firstMatch
        for candidate in [banner, shortLook] where candidate.exists {
            let start = candidate.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let end = candidate.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -1.5))
            start.press(forDuration: 0.05, thenDragTo: end)
            Thread.sleep(forTimeInterval: 0.5)
            break
        }
    }
}
