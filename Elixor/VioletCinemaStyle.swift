import SwiftUI

/// Visual constants that belong only to Violet Cinema. Keep these separate
/// from service, playback, and data-layer code.
enum VioletCinemaStyle {
    static let pageGutter: CGFloat = 20
    static let compactGutter: CGFloat = 16
    static let sectionSpacing: CGFloat = 27
    static let heroCornerRadius: CGFloat = 24
    static let cardCornerRadius: CGFloat = 16

    static let display = Font.system(size: 35, weight: .medium, design: .serif)
    static let sectionTitle = Font.system(size: 24, weight: .medium, design: .serif)
    static let body = Font.system(size: 13, weight: .regular)
    static let eyebrow = Font.system(size: 9, weight: .bold)

    static func eyebrowText(_ value: String) -> some View {
        Text(value.uppercased())
            .font(eyebrow)
            .tracking(2.4)
            .foregroundStyle(ElixorThemePalette.violetCinema.accent)
    }
}

/// A restrained editorial section heading used by Violet Cinema shelves.
struct VioletCinemaSectionHeading: View {
    let eyebrow: String?
    let title: String
    var detail: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                if let eyebrow {
                    VioletCinemaStyle.eyebrowText(eyebrow)
                }
                Text(title)
                    .font(VioletCinemaStyle.sectionTitle)
                    .tracking(-0.45)
                    .foregroundStyle(ElixorThemePalette.violetCinema.primaryText)
                if let detail {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(ElixorThemePalette.violetCinema.secondaryText)
                }
            }
            Spacer(minLength: 4)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ElixorThemePalette.violetCinema.accent)
                    .buttonStyle(.plain)
            }
        }
    }
}

/// Reusable understated surface treatment for Violet Cinema controls and cards.
struct VioletCinemaSurface<Content: View>: View {
    var inset: CGFloat
    let content: Content

    init(inset: CGFloat = 14, @ViewBuilder content: () -> Content) {
        self.inset = inset
        self.content = content()
    }

    var body: some View {
        content
            .padding(inset)
            .background(ElixorThemePalette.violetCinema.surface)
            .clipShape(RoundedRectangle(cornerRadius: VioletCinemaStyle.cardCornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: VioletCinemaStyle.cardCornerRadius, style: .continuous)
                    .strokeBorder(ElixorThemePalette.violetCinema.separator, lineWidth: 1)
            }
    }
}
