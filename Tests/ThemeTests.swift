import SwiftUI
import UIKit
import XCTest
@testable import RestaurantesBrasilia

final class ThemeTests: XCTestCase {
    func testAccentedCuisineCategoriesResolveToTheirMappedIdentity() throws {
        let cases: [(String, String)] = [
            ("Saudável", "saudável"),
            ("Açaí", "açaí"),
            ("Árabe", "árabe"),
            ("Contemporânea", "contemporânea"),
            ("Mediterrânea", "mediterrânea")
        ]
        for (category, key) in cases {
            let mapped = try XCTUnwrap(CuisineStyle.map[key], "map sem a chave \(key)")
            let identity = CuisineStyle.identity(for: category)
            XCTAssertEqual(identity.symbol, mapped.symbol, category)
            XCTAssertEqual(rgba(identity.tint), rgba(mapped.tint), category)
        }
    }

    func testCuisineLookupIgnoresCaseAndAccents() {
        let accented = CuisineStyle.identity(for: "Saudável")
        let upper = CuisineStyle.identity(for: "SAUDAVEL")
        XCTAssertEqual(accented.symbol, "leaf.fill")
        XCTAssertEqual(upper.symbol, accented.symbol)
        XCTAssertEqual(rgba(upper.tint), rgba(accented.tint))

        let acai = CuisineStyle.identity(for: "AÇAÍ")
        XCTAssertEqual(acai.symbol, CuisineStyle.identity(for: "acai").symbol)
        XCTAssertEqual(rgba(acai.tint), rgba(CuisineStyle.identity(for: "Açaí").tint))
    }

    func testUnknownCuisineCategoryFallsBackWithoutCrashing() {
        let unknown = CuisineStyle.identity(for: "Categoria Inexistente")
        XCTAssertEqual(unknown.symbol, "fork.knife")

        let empty = CuisineStyle.identity(for: "")
        XCTAssertEqual(empty.symbol, "fork.knife")
    }

    func testAccentResolvesDifferentlyInLightAndDarkMode() {
        let light = rgba(Theme.accent, style: .light)
        let dark = rgba(Theme.accent, style: .dark)
        XCTAssertNotEqual(light, dark)
        XCTAssertLessThan(relativeLuminance(light), relativeLuminance(dark))
    }

    func testAccentTintIsLighterThanTintInDarkMode() {
        let identity = CuisineStyle.identity(for: "Gastrobar")
        let base = relativeLuminance(rgba(identity.tint, style: .dark))
        let accent = relativeLuminance(rgba(identity.accentTint, style: .dark))
        XCTAssertGreaterThan(accent, base)
    }

    func testTerracottaTextIsLighterInDarkModeThanInLightMode() {
        let light = relativeLuminance(rgba(Theme.terracottaText, style: .light))
        let dark = relativeLuminance(rgba(Theme.terracottaText, style: .dark))
        XCTAssertGreaterThan(dark, light)
    }

    /// Componentes RGBA da cor resolvida para o estilo pedido.
    private func rgba(_ color: Color, style: UIUserInterfaceStyle = .light) -> [CGFloat] {
        let resolved = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return [red, green, blue, alpha]
    }

    /// Luminância relativa WCAG a partir de componentes sRGB.
    private func relativeLuminance(_ components: [CGFloat]) -> Double {
        func linear(_ value: Double) -> Double {
            value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(Double(components[0]))
            + 0.7152 * linear(Double(components[1]))
            + 0.0722 * linear(Double(components[2]))
    }
}
