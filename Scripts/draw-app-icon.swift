import AppKit
import Foundation

// Draws the "sMD" app icon at 1024x1024 and writes a PNG.
// Usage: drawIcon <out.png>

let args = CommandLine.arguments
let outPath = args.count > 1 ? args[1] : "icon.png"
let size = 1024
let S = CGFloat(size)

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
)!

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)!

let canvas = CGRect(x: 0, y: 0, width: S, height: S)
let radius = S * 0.2237
let squircle = NSBezierPath(roundedRect: canvas.insetBy(dx: 0, dy: 0), xRadius: radius, yRadius: radius)
squircle.addClip()

// Base: bright azure (top-left) to deep blue (bottom-right).
NSGradient(colors: [
    NSColor(srgbRed: 0.30, green: 0.56, blue: 1.00, alpha: 1),
    NSColor(srgbRed: 0.09, green: 0.29, blue: 0.86, alpha: 1),
])!.draw(in: canvas, angle: -55)

// Soft top sheen, fading to 0 at the join (y = 0.52S) so there is no seam.
NSGradient(colors: [
    NSColor(white: 1, alpha: 0),
    NSColor(white: 1, alpha: 0.16),
])!.draw(in: CGRect(x: 0, y: S * 0.52, width: S, height: S * 0.48), angle: 90)

// Gentle bottom vignette for depth.
NSGradient(colors: [
    NSColor(white: 0, alpha: 0.16),
    NSColor(white: 0, alpha: 0),
])!.draw(in: CGRect(x: 0, y: 0, width: S, height: S * 0.34), angle: 90)

// Wordmark "sMD", auto-fit to ~60% of the canvas, centered.
let target = S * 0.60
func roundedFont(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight).fontDescriptor
    return NSFont(descriptor: base.withDesign(.rounded) ?? base, size: size)
        ?? NSFont.systemFont(ofSize: size, weight: weight)
}
let probe = ("sMD" as NSString).size(withAttributes: [.font: roundedFont(100, .heavy)])
let fontSize = 100 * target / probe.width
let font = roundedFont(fontSize, .heavy)

let text = "sMD" as NSString
let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
let ts = text.size(withAttributes: attrs)
text.draw(at: NSPoint(x: (S - ts.width) / 2, y: (S - ts.height) / 2), withAttributes: attrs)

// Subtle inner rim for a glass edge.
NSColor.white.withAlphaComponent(0.10).setStroke()
let rim = NSBezierPath(roundedRect: canvas.insetBy(dx: S * 0.012, dy: S * 0.012), xRadius: radius, yRadius: radius)
rim.lineWidth = S * 0.012
rim.stroke()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write("encode failed\n".data(using: .utf8)!)
    exit(1)
}
try! png.write(to: URL(fileURLWithPath: outPath))
FileHandle.standardError.write("wrote \(outPath)\n".data(using: .utf8)!)