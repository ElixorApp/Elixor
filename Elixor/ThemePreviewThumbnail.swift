import SwiftUI

/// A miniature composition preview used in the Appearance theme selector.
/// It deliberately resembles the real app's hierarchy instead of showing
/// a flat color swatch.
struct ThemePreviewThumbnail: View {
    let themeID: String

    private var palette: ElixorThemePalette {
        themeID == ElixorThemeManager.violetCinemaThemeID
            ? .violetCinema
            : .original
    }

    var body: some View {
        ZStack {
            palette.background

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(palette.primaryText.opacity(0.9))
                        .frame(width: 24, height: 3)
                    Spacer(minLength: 0)
                    Circle()
                        .fill(palette.accent)
                        .frame(width: 5, height: 5)
                    Circle()
                        .fill(palette.secondaryText.opacity(0.55))
                        .frame(width: 5, height: 5)
                }

                ZStack(alignment: .bottomLeading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(
                            LinearGradient(
                                colors: [
                                    palette.elevatedSurface,
                                    palette.accent.opacity(0.34),
                                    palette.background
                                ],
                                startPoint: .topTrailing,
                                endPoint: .bottomLeading
                            )
                        )
                    VStack(alignment: .leading, spacing: 2) {
                        RoundedRectangle(cornerRadius: 1)
                            .fill(palette.primaryText.opacity(0.85))
                            .frame(width: 24, height: 3)
                        RoundedRectangle(cornerRadius: 1)
                            .fill(palette.secondaryText.opacity(0.75))
                            .frame(width: 15, height: 2)
                    }
                    .padding(4)
                }
                .frame(height: 34)

                HStack(spacing: 3) {
                    ForEach(0..<3, id: \.self) { index in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(palette.elevatedSurface)
                            .overlay(alignment: .bottomLeading) {
                                RoundedRectangle(cornerRadius: 1)
                                    .fill(index == 0 ? palette.accent : palette.secondaryText.opacity(0.35))
                                    .frame(height: 2)
                                    .padding(2)
                            }
                    }
                }
                .frame(height: 19)

                Spacer(minLength: 0)

                Capsule()
                    .fill(palette.separator)
                    .frame(height: 2)
            }
            .padding(6)
        }
        .frame(width: 72, height: 88)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(palette.separator, lineWidth: 0.75)
        }
        .accessibilityHidden(true)
    }
}
