#!/usr/bin/env swift
import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icon.swift <output-iconset-dir>\n", stderr)
    exit(1)
}

let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let specs: [(filename: String, pixels: Int, points: Int)] = [
    ("icon_16x16.png", 16, 16),
    ("icon_16x16@2x.png", 32, 16),
    ("icon_32x32.png", 32, 32),
    ("icon_32x32@2x.png", 64, 32),
    ("icon_128x128.png", 128, 128),
    ("icon_128x128@2x.png", 256, 128),
    ("icon_256x256.png", 256, 256),
    ("icon_256x256@2x.png", 512, 256),
    ("icon_512x512.png", 512, 512),
    ("icon_512x512@2x.png", 1024, 512)
]

func renderIcon(pixels: Int, points: Int) -> Data? {
    let px = CGFloat(pixels)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .calibratedRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = context

    let cg = context.cgContext
    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)

    let inset = px * 0.08
    let rect = CGRect(x: inset, y: inset, width: px - inset * 2, height: px - inset * 2)
    let cornerRadius = rect.width * 0.225
    let squircle = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)

    // Deep midnight-to-indigo gradient background
    cg.saveGState()
    squircle.addClip()
    let bgGradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.09, green: 0.13, blue: 0.24, alpha: 1.0),
        NSColor(calibratedRed: 0.06, green: 0.09, blue: 0.17, alpha: 1.0)
    ])
    bgGradient?.draw(in: rect, angle: -55)

    // Subtle radial glow behind emblem
    let glowCenter = NSPoint(x: px * 0.52, y: px * 0.56)
    let glowGradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.16, green: 0.68, blue: 0.92, alpha: 0.35),
        NSColor(calibratedRed: 0.98, green: 0.58, blue: 0.16, alpha: 0.12),
        NSColor.clear
    ])
    glowGradient?.draw(fromCenter: glowCenter, radius: 0, toCenter: glowCenter, radius: px * 0.42, options: [])
    cg.restoreGState()

    // Crisp rim highlight
    NSColor.white.withAlphaComponent(0.24).setStroke()
    squircle.lineWidth = max(1.0, px * 0.016)
    squircle.stroke()

    // Central SF Symbol emblem (bolt.shield.fill)
    let symbolConfig = NSImage.SymbolConfiguration(pointSize: px * 0.44, weight: .semibold)
    if let symbol = NSImage(systemSymbolName: "bolt.shield.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(symbolConfig) {
        let tinted = NSImage(size: symbol.size)
        tinted.lockFocus()
        let symRect = NSRect(origin: .zero, size: symbol.size)
        let symGrad = NSGradient(colors: [
            NSColor(calibratedRed: 1.0, green: 0.72, blue: 0.24, alpha: 1.0),
            NSColor(calibratedRed: 0.25, green: 0.85, blue: 0.98, alpha: 1.0)
        ])
        symGrad?.draw(in: symRect, angle: -65)
        symbol.draw(in: symRect, from: .zero, operation: .destinationIn, fraction: 1.0)
        tinted.unlockFocus()

        let drawRect = NSRect(
            x: (px - symbol.size.width) / 2.0,
            y: (px - symbol.size.height) / 2.0,
            width: symbol.size.width,
            height: symbol.size.height
        )
        tinted.draw(in: drawRect)
    }

    NSGraphicsContext.restoreGraphicsState()
    // Set logical point size so @2x assets carry 144 DPI metadata expected by iconutil.
    rep.size = NSSize(width: points, height: points)
    return rep.representation(using: .png, properties: [:])
}

for spec in specs {
    if let data = renderIcon(pixels: spec.pixels, points: spec.points) {
        try data.write(to: iconsetURL.appendingPathComponent(spec.filename))
    }
}
