import AppKit
import Foundation

// Draws the sMarkdown app icon at 1024x1024: the official Markdown mark
// (rounded border + bold "M" + down arrow) over a blue squircle, with an
// optional faint "S" watermark. Usage: drawIcon <out.png>

let args = CommandLine.arguments
let outPath = args.count > 1 ? args[1] : "icon.png"
let watermark = ProcessInfo.processInfo.environment["SMD_WATERMARK"] != "0"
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
NSBezierPath(roundedRect: canvas, xRadius: radius, yRadius: radius).addClip()

// Base gradient in the app's dark document-background tone, plus sheen,
// vignette and rim.
NSGradient(colors: [
    NSColor(srgbRed: 0.125, green: 0.125, blue: 0.155, alpha: 1),
    NSColor(srgbRed: 0.075, green: 0.075, blue: 0.095, alpha: 1),
])!.draw(in: canvas, angle: -55)
NSGradient(colors: [NSColor(white: 1, alpha: 0), NSColor(white: 1, alpha: 0.08)])!
    .draw(in: CGRect(x: 0, y: S * 0.52, width: S, height: S * 0.48), angle: 90)
NSGradient(colors: [NSColor(white: 0, alpha: 0.20), NSColor(white: 0, alpha: 0)])!
    .draw(in: CGRect(x: 0, y: 0, width: S, height: S * 0.34), angle: 90)

func roundedFont(_ pt: CGFloat, _ weight: NSFont.Weight) -> NSFont {
    let base = NSFont.systemFont(ofSize: pt, weight: weight).fontDescriptor
    return NSFont(descriptor: base.withDesign(.rounded) ?? base, size: pt)
        ?? NSFont.systemFont(ofSize: pt, weight: weight)
}

let white = NSColor.white

// Faint "S" watermark behind the mark.
if watermark {
    let sFont = roundedFont(S * 0.98, .light)
    let sAttrs: [NSAttributedString.Key: Any] = [.font: sFont, .foregroundColor: white.withAlphaComponent(0.10)]
    let sSize = ("S" as NSString).size(withAttributes: sAttrs)
    ("S" as NSString).draw(
        at: NSPoint(x: (S - sSize.width) / 2, y: (S - sSize.height) / 2),
        withAttributes: sAttrs)
}

// The Markdown mark: rounded border + "M" + down arrow, centered.
let border = CGRect(x: S * 0.16, y: S * 0.31, width: S * 0.68, height: S * 0.38)
let stroke = S * 0.030
white.setStroke()
let borderPath = NSBezierPath(roundedRect: border.insetBy(dx: stroke / 2, dy: stroke / 2),
                              xRadius: S * 0.055, yRadius: S * 0.055)
borderPath.lineWidth = stroke
borderPath.stroke()

// Content inside the border: M then arrow, centered as a group.
let mFont = roundedFont(S * 0.235, .heavy)
let mAttrs: [NSAttributedString.Key: Any] = [.font: mFont, .foregroundColor: white]
let mSize = ("M" as NSString).size(withAttributes: mAttrs)

let arrowH = S * 0.20
let arrowW = arrowH * 0.66
let headH = arrowH * 0.52
let stemW = arrowH * 0.24
let gap = S * 0.045

let groupW = mSize.width + gap + arrowW
let startX = (S - groupW) / 2
let midY = border.midY

("M" as NSString).draw(
    at: NSPoint(x: startX, y: midY - mSize.height / 2), withAttributes: mAttrs)

white.setFill()
let cx = startX + mSize.width + gap + arrowW / 2
let top = midY + arrowH / 2
let headTop = top - headH
// stem
NSBezierPath(rect: CGRect(x: cx - stemW / 2, y: headTop, width: stemW, height: top - headTop)).fill()
// head
let head = NSBezierPath()
head.move(to: NSPoint(x: cx - arrowW / 2, y: headTop))
head.line(to: NSPoint(x: cx + arrowW / 2, y: headTop))
head.line(to: NSPoint(x: cx, y: top - arrowH))
head.close()
head.fill()

// Subtle inner rim.
white.withAlphaComponent(0.10).setStroke()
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