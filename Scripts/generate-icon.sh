#!/usr/bin/env bash
set -euo pipefail

OUTPUT_ICNS="${1:-AppIcon.icns}"
mkdir -p "$(dirname "$OUTPUT_ICNS")"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

ICONSET_DIR="$TMP_DIR/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"

# 使用内置 Swift + CoreGraphics 绘制圆角渐变菜单栏主题图标，无外部图片依赖
swift - "$ICONSET_DIR" <<'SWIFT'
import AppKit
import Foundation

guard CommandLine.arguments.count > 1 else {
    fputs("Error: missing output iconset directory\n", stderr)
    exit(1)
}
let outDir = URL(fileURLWithPath: CommandLine.arguments[1])
let sizes: [(Int, String)] = [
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

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ), let context = NSGraphicsContext(bitmapImageRep: rep) else {
        return nil
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    defer { NSGraphicsContext.restoreGraphicsState() }

    let inset = s * 0.08
    let cardRect = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = s * 0.22
    let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: radius, yRadius: radius)

    if let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.14, green: 0.22, blue: 0.38, alpha: 1.0),
        NSColor(calibratedRed: 0.08, green: 0.11, blue: 0.19, alpha: 1.0),
    ]) {
        gradient.draw(in: cardPath, angle: -90)
    } else {
        NSColor(calibratedRed: 0.11, green: 0.16, blue: 0.28, alpha: 1.0).setFill()
        cardPath.fill()
    }

    let barH = s * 0.15
    let barRect = NSRect(
        x: cardRect.minX + s * 0.08,
        y: cardRect.maxY - s * 0.12 - barH,
        width: cardRect.width - s * 0.16,
        height: barH
    )
    let barPath = NSBezierPath(roundedRect: barRect, xRadius: barH * 0.45, yRadius: barH * 0.45)
    NSColor(calibratedWhite: 1.0, alpha: 0.22).setFill()
    barPath.fill()

    let dotR = s * 0.048
    let dotY = cardRect.midY - s * 0.07
    let spacing = s * 0.16
    for i in -1...1 {
        let cx = cardRect.midX + CGFloat(i) * spacing
        let dotRect = NSRect(x: cx - dotR, y: dotY - dotR, width: dotR * 2, height: dotR * 2)
        let dotPath = NSBezierPath(ovalIn: dotRect)
        let alpha: CGFloat = (i == 0) ? 1.0 : 0.72
        NSColor(calibratedRed: 0.40, green: 0.76, blue: 1.0, alpha: alpha).setFill()
        dotPath.fill()
    }

    let dockH = s * 0.11
    let dockRect = NSRect(
        x: cardRect.midX - s * 0.26,
        y: cardRect.minY + s * 0.14,
        width: s * 0.52,
        height: dockH
    )
    let dockPath = NSBezierPath(roundedRect: dockRect, xRadius: dockH * 0.5, yRadius: dockH * 0.5)
    NSColor(calibratedWhite: 1.0, alpha: 0.88).setFill()
    dockPath.fill()

    NSColor(calibratedWhite: 1.0, alpha: 0.18).setStroke()
    cardPath.lineWidth = max(1.0, s * 0.012)
    cardPath.stroke()

    return rep.representation(using: .png, properties: [:])
}

for (size, filename) in sizes {
    guard let data = renderIcon(size: size) else {
        fputs("Error: failed to render icon size \(size)\n", stderr)
        exit(1)
    }
    try data.write(to: outDir.appendingPathComponent(filename))
}
SWIFT

iconutil -c icns "$ICONSET_DIR" -o "$OUTPUT_ICNS"
