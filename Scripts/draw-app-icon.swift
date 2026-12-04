import AppKit
import Foundation

// Draws a modern "sMD↓" app icon at 1024x1024 and writes a PNG.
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
let squircle = NSBezierPath(roundedRect: canvas, xRadius: radius, yRadius: radius)
squircle.addClip()

// Smooth diagonal gradient (indigo -> violet).
NSGradient(colors: [
    NSColor(srgbRed: 0.32, green: 0.35, blue: 0.86, alpha: 1),
    NSColor(srgbRed: 0.56, green: 0.31, blue: 0.90, alpha: 1),
])!.draw(in: canvas, angle: -50)

// Soft top sheen over the TOP half only, fading to 0 exactly at the join
// (y = 0.5S) so there is no hard seam. Bottom of rect = alpha 0, top = 0.10.
NSGradient(colors: [
    NSColor(white: 1, alpha: 0),
    NSColor(white: 1, alpha: 0.10),
])!.draw(in: CGRect(x: 0, y: S * 0.5, width: S, height: S * 0.5), angle: 90)

// Wordmark "sMD" + down arrow, centered as a group.
let fontSize: CGFloat = 320
let baseDesc = NSFont.systemFont(ofSize: fontSize, weight: .bold).fontDescriptor
let font = NSFont(descriptor: baseDesc.withDesign(.rounded) ?? baseDesc, size: fontSize)
    ?? NSFont.systemFont(ofSize: fontSize, weight: .bold)

let text = "sMD" as NSString
let textAttrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
let textSize = text.size(withAttributes: textAttrs)

let arrowH = fontSize * 0.66
let arrowW = arrowH * 0.72
let gap = fontSize * 0.15
let groupW = textSize.width + gap + arrowW
let startX = (S - groupW) / 2
let centerY = S / 2

// Text vertically centered (AppKit is bottom-up).
text.draw(at: NSPoint(x: startX, y: centerY - textSize.height / 2), withAttributes: textAttrs)

// Down arrow to the right of the wordmark, optically centered on the text.
NSColor.white.setFill()
let arrowX = startX + textSize.width + gap
let arrowTop = centerY + arrowH / 2
let arrowBottom = centerY - arrowH / 2
let headH = arrowH * 0.50
let shaftW = arrowH * 0.34

let head = NSBezierPath()
head.move(to: NSPoint(x: arrowX, y: arrowBottom + headH))
head.line(to: NSPoint(x: arrowX + arrowW, y: arrowBottom + headH))
head.line(to: NSPoint(x: arrowX + arrowW / 2, y: arrowBottom))
head.close()
head.fill()

let shaft = NSBezierPath(roundedRect: CGRect(
    x: arrowX + (arrowW - shaftW) / 2,
    y: arrowBottom + headH * 0.55,
    width: shaftW,
    height: arrowTop - (arrowBottom + headH * 0.55)
), xRadius: shaftW / 2, yRadius: shaftW / 2)
shaft.fill()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write("encode failed\n".data(using: .utf8)!)
    exit(1)
}
try! png.write(to: URL(fileURLWithPath: outPath))
FileHandle.standardError.write("wrote \(outPath)\n".data(using: .utf8)!)
