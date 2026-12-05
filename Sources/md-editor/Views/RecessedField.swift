import SwiftUI

/// The app's recessed input look, in the direction system search fields
/// sink: darker than the canvas in dark mode (glass would brighten and
/// read as a raised slab), a whisper of black in light, moderate radius,
/// hairline border. Shared by the welcome search and the find bar so both
/// read as fields, not chrome.
struct RecessedField<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: WelcomeTokens.Metric.radiusSmall,
                                 style: .continuous)
                    .fill(fill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: WelcomeTokens.Metric.radiusSmall,
                                 style: .continuous)
                    .strokeBorder(WelcomeTokens.hairline, lineWidth: 1)
            )
    }

    @MainActor private var fill: Color {
        WelcomeTokens.isDark ? Color.black.opacity(0.22) : Color.black.opacity(0.04)
    }
}