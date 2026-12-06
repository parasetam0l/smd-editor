import Foundation
import Testing

@testable import md_editor

@Test func stepsStayInsideTheSupportedRange() {
    #expect(TextSize.increased(TextSize.maximum) == TextSize.maximum)
    #expect(TextSize.decreased(TextSize.minimum) == TextSize.minimum)
    #expect(TextSize.increased(TextSize.standard) == TextSize.standard + 1)
    #expect(TextSize.decreased(TextSize.standard) == TextSize.standard - 1)
}

@Test func outOfRangeSizesAreClamped() {
    #expect(TextSize.clamped(4) == TextSize.minimum)
    #expect(TextSize.clamped(200) == TextSize.maximum)
    // Sizes come back from UserDefaults as a Double; a fractional one rounds.
    #expect(TextSize.clamped(16.4) == 16)
}

@Test func previewZoomTracksThePointSize() {
    #expect(TextSize.previewZoom(for: TextSize.standard) == 1)
    // An over-large value is clamped before it becomes a zoom factor.
    #expect(abs(TextSize.previewZoom(for: 200) - TextSize.maximum / TextSize.standard) < 0.0001)
    #expect(TextSize.previewZoom(for: TextSize.minimum) < 1)
}
