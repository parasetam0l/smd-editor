import AppKit
import Testing

@testable import md_editor

/// The welcome screen's primary action carries white type. These pin the rule
/// that decides when the accent may stay as-is and when it has to move.
/// Contrast is measured against the resolved sRGB colours, not by eye.

private func luminance(_ color: NSColor) -> CGFloat {
    guard let c = color.usingColorSpace(.sRGB) else { return 0 }
    func linear(_ value: CGFloat) -> CGFloat {
        value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(c.redComponent)
        + 0.7152 * linear(c.greenComponent)
        + 0.0722 * linear(c.blueComponent)
}

private func contrast(_ a: NSColor, _ b: NSColor) -> CGFloat {
    let first = luminance(a)
    let second = luminance(b)
    return (max(first, second) + 0.05) / (min(first, second) + 0.05)
}

@Test func defaultBlueKeepsWhiteType() {
    let blue = NSColor(srgbRed: 0, green: 0.478, blue: 1, alpha: 1)
    let style = WelcomeTokens.accentButtonStyle(for: blue)
    #expect(style.usesWhiteLabel)
    #expect(contrast(style.fill, .white) >= 4.5)
}

@Test func lightAccentKeepsItsColourAndTakesBlackType() {
    let yellow = NSColor(srgbRed: 1, green: 0.8, blue: 0, alpha: 1)
    let style = WelcomeTokens.accentButtonStyle(for: yellow)
    #expect(!style.usesWhiteLabel)
    #expect(contrast(style.fill, .black) >= 4.5)
}

@Test func everySystemAccentProducesALegibleButton() {
    let accents: [NSColor] = [.systemBlue, .systemRed, .systemGreen, .systemOrange,
                              .systemPink, .systemPurple, .systemTeal,
                              .systemYellow, .systemGray]
    for accent in accents {
        let style = WelcomeTokens.accentButtonStyle(for: accent)
        let label: NSColor = style.usesWhiteLabel ? .white : .black
        let ratio = contrast(style.fill, label)
        #expect(ratio >= 4.5, "accent \(accent) resolved to \(ratio):1")
    }
}
