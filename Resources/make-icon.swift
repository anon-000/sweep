// Renders the 1024×1024 app icon: a gradient squircle with a sparkle-over-drive glyph.
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
let size: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let path = NSBezierPath(roundedRect: body, xRadius: 186, yRadius: 186)

// Soft drop shadow
NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
shadow.shadowBlurRadius = 30
shadow.shadowOffset = NSSize(width: 0, height: -12)
shadow.set()
NSColor.black.setFill()
path.fill()
NSGraphicsContext.restoreGraphicsState()

// Gradient body
NSGradient(colors: [
    NSColor(srgbRed: 0.13, green: 0.83, blue: 0.93, alpha: 1),
    NSColor(srgbRed: 0.55, green: 0.36, blue: 0.96, alpha: 1),
    NSColor(srgbRed: 0.93, green: 0.28, blue: 0.60, alpha: 1),
])!.draw(in: path, angle: -55)

// Glossy highlight
NSGraphicsContext.saveGraphicsState()
path.addClip()
NSGradient(colors: [NSColor.white.withAlphaComponent(0.28), NSColor.white.withAlphaComponent(0)])!
    .draw(in: NSRect(x: 100, y: 520, width: 824, height: 404), angle: -90)
NSGraphicsContext.restoreGraphicsState()

func symbol(_ name: String, _ pt: CGFloat, _ rect: NSRect) {
    let cfg = NSImage.SymbolConfiguration(pointSize: pt, weight: .semibold)
        .applying(.init(paletteColors: [.white]))
    guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) else { return }
    let s = img.size
    let scale = min(rect.width / s.width, rect.height / s.height)
    let w = s.width * scale, h = s.height * scale
    img.draw(in: NSRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h))
}

symbol("internaldrive.fill", 400, NSRect(x: 230, y: 250, width: 564, height: 420))
symbol("sparkles", 260, NSRect(x: 560, y: 560, width: 280, height: 280))

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
