import AppKit
import Foundation

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    FileHandle.standardError.write(Data("usage: make-icon.swift <output.png>\n".utf8))
    exit(1)
}
let outputURL = URL(fileURLWithPath: arguments[1])
let canvas: CGFloat = 1024

let mint = NSColor(srgbRed: 185 / 255, green: 248 / 255, blue: 74 / 255, alpha: 1)
let deepMint = NSColor(srgbRed: 148 / 255, green: 214 / 255, blue: 54 / 255, alpha: 1)

let image = NSImage(size: NSSize(width: canvas, height: canvas))
image.lockFocus()
guard NSGraphicsContext.current != nil else { exit(1) }

let inset: CGFloat = 52
let body = NSBezierPath(
    roundedRect: NSRect(x: inset, y: inset, width: canvas - inset * 2, height: canvas - inset * 2),
    xRadius: 224,
    yRadius: 224
)
NSGradient(starting: mint, ending: deepMint)?.draw(in: body, angle: -90)

// Soft inner highlight.
let highlight = NSBezierPath(
    ovalIn: NSRect(x: 150, y: 520, width: 724, height: 420)
)
NSColor.white.withAlphaComponent(0.10).setFill()
highlight.fill()

let configuration = NSImage.SymbolConfiguration(pointSize: 560, weight: .bold)
if let symbol = NSImage(systemSymbolName: "dollarsign.circle.fill", accessibilityDescription: nil)?
    .withSymbolConfiguration(configuration) {
    let symbolSize = symbol.size
    let origin = NSPoint(
        x: (canvas - symbolSize.width) / 2,
        y: (canvas - symbolSize.height) / 2
    )
    symbol.draw(
        in: NSRect(origin: origin, size: symbolSize),
        from: .zero,
        operation: .sourceOver,
        fraction: 1
    )
}

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let representation = NSBitmapImageRep(data: tiff),
      let png = representation.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write(Data("failed to render icon\n".utf8))
    exit(1)
}
try png.write(to: outputURL)
