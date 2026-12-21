import SwiftUI
import Combine

/// Shared semantic colors for the app. New visual themes are added here,
/// then every screen consumes the same palette instead of defining its own colors.
struct ElixorThemePalette {
    let background: Color
    let surface: Color
    let elevatedSurface: Color
    let accent: Color
    let primaryText: Color
    let secondaryText: Color
    let separator: Color
    let preferredColorScheme: ColorScheme

    static let original = ElixorThemePalette(
        background: Color(red: 0.027, green: 0.035, blue: 0.058),
        surface: Color(red: 0.075, green: 0.086, blue: 0.125),
        elevatedSurface: Color(red: 0.105, green: 0.118, blue: 0.16),
        accent: Color(red: 0.84, green: 0.70, blue: 0.43),
        primaryText: Color(red: 0.97, green: 0.96, blue: 0.93),
        secondaryText: Color.white.opacity(0.62),
        separator: Color.white.opacity(0.12),
        preferredColorScheme: .dark
    )
}

/// Central theme state. The v1.1 palette is intentionally the only active
/// theme in this foundation commit; additional palettes will be introduced
/// as individually designed themes in the next phase.
@MainActor
final class ElixorThemeManager: ObservableObject {
    static let shared = ElixorThemeManager()

    static let originalThemeID = "original"
    private let themeDefaultsKey = "elixor.appearance.theme"
    @Published private(set) var selectedThemeID: String

    private init() {
        let saved = UserDefaults.standard.string(forKey: themeDefaultsKey)
        selectedThemeID = saved ?? Self.originalThemeID
        if selectedThemeID != Self.originalThemeID {
            selectedThemeID = Self.originalThemeID
            UserDefaults.standard.set(Self.originalThemeID, forKey: themeDefaultsKey)
        }
    }

    var palette: ElixorThemePalette {
        // Future theme palettes are registered here. Unknown IDs safely fall
        // back to the release palette instead of leaving the UI unstyled.
        ElixorThemePalette.original
    }

    var displayName: String { "Original" }

    func selectTheme(id: String) {
        // Only registered themes can be selected. The release theme remains
        // the sole registered option until the five new designs are ready.
        guard id == Self.originalThemeID else { return }
        selectedThemeID = id
        UserDefaults.standard.set(id, forKey: themeDefaultsKey)
    }
}
