import SwiftUI
import Combine

/// A theme's screen-composition identity is separate from its semantic colors.
/// New themes can introduce distinct layouts without coupling layout decisions
/// to palette values or hard-coded theme identifiers.
enum ElixorThemeComposition {
    case original
    case amethyst
}

/// Shared semantic colors for the app. Screens should consume semantic roles
/// from the active palette rather than defining theme-specific colors locally.
struct ElixorThemePalette {
    let background: Color
    let surface: Color
    let elevatedSurface: Color
    let accent: Color
    let secondaryAccent: Color
    let primaryText: Color
    let secondaryText: Color
    let separator: Color
    let preferredColorScheme: ColorScheme

    static let original = ElixorThemePalette(
        background: Color(red: 0.027, green: 0.035, blue: 0.058),
        surface: Color(red: 0.075, green: 0.086, blue: 0.125),
        elevatedSurface: Color(red: 0.105, green: 0.118, blue: 0.16),
        accent: Color(red: 0.84, green: 0.70, blue: 0.43),
        secondaryAccent: Color(red: 0.72, green: 0.57, blue: 0.34),
        primaryText: Color(red: 0.97, green: 0.96, blue: 0.93),
        secondaryText: Color.white.opacity(0.62),
        separator: Color.white.opacity(0.12),
        preferredColorScheme: .dark
    )

    /// Amethyst's semantic palette. It is registered for design and
    /// preview work, but remains unavailable for selection until every screen
    /// has been implemented and regression-tested.
    static let violetCinema = ElixorThemePalette(
        background: Color(red: 0.025, green: 0.012, blue: 0.040),
        surface: Color(red: 0.075, green: 0.035, blue: 0.105),
        elevatedSurface: Color(red: 0.115, green: 0.055, blue: 0.155),
        accent: Color(red: 0.66, green: 0.39, blue: 0.91),
        secondaryAccent: Color(red: 0.82, green: 0.43, blue: 0.77),
        primaryText: Color(red: 0.96, green: 0.94, blue: 0.98),
        secondaryText: Color(red: 0.72, green: 0.68, blue: 0.77),
        separator: Color(red: 0.52, green: 0.37, blue: 0.62).opacity(0.22),
        preferredColorScheme: .dark
    )
}

struct ElixorThemeDefinition: Identifiable {
    let id: String
    let name: String
    let subtitle: String
    let palette: ElixorThemePalette
    let composition: ElixorThemeComposition
    let isSelectable: Bool

    static let original = ElixorThemeDefinition(
        id: ElixorThemeManager.originalThemeID,
        name: "Original",
        subtitle: "The original Elixor v1.1 design",
        palette: .original,
        composition: .original,
        isSelectable: true
    )

    static let violetCinema = ElixorThemeDefinition(
        id: ElixorThemeManager.violetCinemaThemeID,
        name: "Amethyst",
        subtitle: "A completely new layout and visual identity",
        palette: .violetCinema,
        composition: .amethyst,
        isSelectable: true
    )

    static let all: [ElixorThemeDefinition] = [.original, .violetCinema]
}

/// Central theme state. Original remains the first-launch default; Amethyst
/// is selectable on the development branch for incremental visual testing.
@MainActor
final class ElixorThemeManager: ObservableObject {
    static let shared = ElixorThemeManager()

    static let originalThemeID = "original"
    static let violetCinemaThemeID = "violet-cinema"

    private let themeDefaultsKey = "elixor.appearance.theme"
    @Published private(set) var selectedThemeID: String

    private init() {
        let saved = UserDefaults.standard.string(forKey: themeDefaultsKey)
        let selectableIDs = Set(ElixorThemeDefinition.all.filter(\.isSelectable).map(\.id))
        selectedThemeID = saved.flatMap { selectableIDs.contains($0) ? $0 : nil } ?? Self.originalThemeID
        if saved != selectedThemeID {
            UserDefaults.standard.set(selectedThemeID, forKey: themeDefaultsKey)
        }
    }

    var activeDefinition: ElixorThemeDefinition {
        ElixorThemeDefinition.all.first(where: { $0.id == selectedThemeID && $0.isSelectable })
            ?? .original
    }

    var palette: ElixorThemePalette { activeDefinition.palette }
    var composition: ElixorThemeComposition { activeDefinition.composition }
    var displayName: String { activeDefinition.name }

    func selectTheme(id: String) {
        guard let definition = ElixorThemeDefinition.all.first(where: { $0.id == id }),
              definition.isSelectable else { return }
        selectedThemeID = definition.id
        UserDefaults.standard.set(definition.id, forKey: themeDefaultsKey)
    }
}
