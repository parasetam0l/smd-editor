import SwiftUI

/// The app's recessed input look, in the direction system search fields
/// sink: darker than the canvas in dark mode (glass would brighten and
/// read as a raised slab), a whisper of black in light, moderate radius,
/// hairline border. Shared by the welcome search and the find bar so both
/// read as fields, not chrome.
struct RecessedField<Content: View>: View {
    var height: CGFloat = 30
    var horizontalPadding: CGFloat = 10
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(.horizontal, horizontalPadding)
            .frame(height: height)
            .background(
                RoundedRectangle(cornerRadius: WelcomeTokens.Metric.radiusSmall,
                                 style: .continuous)
                    .fill(Self.fill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: WelcomeTokens.Metric.radiusSmall,
                                 style: .continuous)
                    .strokeBorder(WelcomeTokens.hairline, lineWidth: 1)
            )
    }

    @MainActor static var fill: Color {
        WelcomeTokens.isDark ? Color.black.opacity(0.22) : Color.black.opacity(0.04)
    }
}