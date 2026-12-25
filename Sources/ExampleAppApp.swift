import SwiftUI

@main
struct RestaurantesBrasiliaApp: App {
    var body: some Scene {
        WindowGroup {
            #if DEBUG
            ContentView()
                .preferredColorScheme(Self.debugUITestColorScheme)
            #else
            ContentView()
            #endif
        }
    }

    #if DEBUG
    /// Hook só para as capturas de UI do CI: lê `-ui-test-appearance dark|light` dos
    /// launch arguments. Sem o argumento (ou com outro valor) retorna nil, e
    /// `preferredColorScheme(nil)` deixa o app seguir o sistema. Não existe em Release.
    private static var debugUITestColorScheme: ColorScheme? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "-ui-test-appearance"),
              arguments.indices.contains(flag + 1) else {
            return nil
        }
        switch arguments[flag + 1] {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }
    #endif
}
