#!/usr/bin/env swift
// Renders the SevenZip app icon into an .icns file.
// Usage: swift Tools/make_icon.swift Resources/AppIcon.icns

import AppKit

let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/AppIcon.icns"
let outputURL = URL(fileURLWithPath: outputPath)
let iconsetURL = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("SevenZipIcon-\(ProcessInfo.processInfo.processIdentifier).iconset")

let variants: [(pixel: Int, name: String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png"),
]

func renderIcon(pixelSize: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }
    rep.size = NSSize(width: pixelSize, height: pixelSize)

    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    defer { NSGraphicsContext.restoreGraphicsState() }

    let cg = ctx.cgContext
    let scale = CGFloat(pixelSize) / 1024.0
    cg.scaleBy(x: scale, y: scale)
    cg.clear(CGRect(x: 0, y: 0, width: 1024, height: 1024))

    let iconRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let bgPath = NSBezierPath(roundedRect: iconRect, xRadius: 185, yRadius: 185)

    // Soft drop shadow beneath the rounded square.
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = 26
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.set()
    NSColor(calibratedRed: 0.12, green: 0.14, blue: 0.17, alpha: 1).setFill()
    bgPath.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Graphite vertical gradient.
    if let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.27, green: 0.30, blue: 0.35, alpha: 1),
        NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.13, alpha: 1),
    ]) {
        gradient.draw(in: bgPath, angle: -90)
    }

    // Subtle top glow clipped to the icon shape.
    NSGraphicsContext.saveGraphicsState()
    bgPath.addClip()
    let glow = NSBezierPath(ovalIn: CGRect(x: 60, y: 540, width: 904, height: 480))
    NSColor.white.withAlphaComponent(0.08).setFill()
    glow.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Thin inner highlight border.
    let strokePath = NSBezierPath(roundedRect: iconRect.insetBy(dx: 5, dy: 5), xRadius: 181, yRadius: 181)
    NSColor.white.withAlphaComponent(0.12).setStroke()
    strokePath.lineWidth = 7
    strokePath.stroke()

    // Orange "7z" glyph.
    let baseFont = NSFont.systemFont(ofSize: 430, weight: .heavy)
    let descriptor = baseFont.fontDescriptor.withDesign(.rounded) ?? baseFont.fontDescriptor
    let font = NSFont(descriptor: descriptor, size: 430) ?? baseFont
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    let attributes: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: NSColor(calibratedRed: 1.0, green: 0.56, blue: 0.09, alpha: 1.0),
        .paragraphStyle: paragraph,
        .kern: -16,
    ]
    let text = NSAttributedString(string: "7z", attributes: attributes)
    let textSize = text.size()
    let textRect = CGRect(
        x: 0,
        y: (1024 - textSize.height) / 2.0 - 4,
        width: 1024,
        height: textSize.height
    )

    NSGraphicsContext.saveGraphicsState()
    let textShadow = NSShadow()
    textShadow.shadowColor = NSColor.black.withAlphaComponent(0.5)
    textShadow.shadowBlurRadius = 22
    textShadow.shadowOffset = NSSize(width: 0, height: -14)
    textShadow.set()
    text.draw(in: textRect)
    NSGraphicsContext.restoreGraphicsState()

    return rep.representation(using: .png, properties: [:])
}

let fm = FileManager.default
try? fm.removeItem(at: iconsetURL)
try fm.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

for variant in variants {
    guard let data = renderIcon(pixelSize: variant.pixel) else {
        fputs("Failed to render \(variant.name)\n", stderr)
        exit(1)
    }
    try data.write(to: iconsetURL.appendingPathComponent(variant.name))
}

try fm.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)

let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconsetURL.path, "-o", outputURL.path]
try task.run()
task.waitUntilExit()
try? fm.removeItem(at: iconsetURL)

if task.terminationStatus != 0 {
    fputs("iconutil failed with status \(task.terminationStatus)\n", stderr)
    exit(task.terminationStatus)
}
print("Wrote \(outputURL.path)")
