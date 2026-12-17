#!/usr/bin/env bash
# Draws the app icon (a droid glyph on Factory Dark) with the system's Swift and packs every
# .icns size. The result is committed as Sources/DroidHUD/Resources/AppIcon.icns, which
# scripts/bundle-app.sh copies into the app; rerun this after changing the drawing.
#
#   scripts/make-icon.sh                          rewrite Sources/DroidHUD/Resources/AppIcon.icns
#   scripts/make-icon.sh <out.icns> [preview.png] write elsewhere, plus a 1024px PNG preview
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname)" == "Darwin" ]] || { echo "make-icon.sh needs macOS (AppKit and iconutil)." >&2; exit 1; }

out="${1:-Sources/DroidHUD/Resources/AppIcon.icns}"
preview="${2:-}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/AppIcon.iconset"

cat > "$work/icon.swift" <<'SWIFT'
import AppKit

// Factory Dark: near-black surface, warm off-white ink, warm gray hairlines.
let ink = CGColor(srgbRed: 0xF4 / 255, green: 0xF1 / 255, blue: 0xEF / 255, alpha: 1)
let bracket = CGColor(srgbRed: 0x8A / 255, green: 0x83 / 255, blue: 0x80 / 255, alpha: 1)
let hairline = CGColor(srgbRed: 0x2E / 255, green: 0x2C / 255, blue: 0x2B / 255, alpha: 1)
let top = CGColor(srgbRed: 0x17 / 255, green: 0x16 / 255, blue: 0x16 / 255, alpha: 1)
let bottom = CGColor(srgbRed: 0x04 / 255, green: 0x04 / 255, blue: 0x04 / 255, alpha: 1)

/// Draws the icon at `px` pixels. Coordinates are in a 1024-unit square, y up.
func render(_ px: Int) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let s = CGFloat(px) / 1024
    ctx.scaleBy(x: s, y: s)
    let small = px <= 32
    // Below 64px the glyph drops its details and thickens so it still reads as a droid.
    let detailed = px >= 64
    let minStroke = 1.6 / s

    // Body: Apple's macOS icon grid (824 on 1024, ~185 radius); a little larger at tiny sizes.
    let inset: CGFloat = small ? 64 : 100
    let body = CGRect(x: inset, y: inset, width: 1024 - 2 * inset, height: 1024 - 2 * inset)
    let radius = body.width * 0.225
    let bodyPath = CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil)
    if px >= 128 {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: CGColor(gray: 0, alpha: 0.45))
        ctx.addPath(bodyPath)
        ctx.setFillColor(bottom)
        ctx.fillPath()
        ctx.restoreGState()
    }
    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: space, colors: [top, bottom] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: body.maxY), end: CGPoint(x: 512, y: body.minY), options: [])
    ctx.restoreGState()
    ctx.addPath(CGPath(roundedRect: body.insetBy(dx: 2, dy: 2), cornerWidth: radius - 2, cornerHeight: radius - 2, transform: nil))
    ctx.setStrokeColor(hairline)
    ctx.setLineWidth(max(4, minStroke * 0.6))
    ctx.strokePath()

    // HUD corner brackets around the droid.
    if detailed {
        let b = CGRect(x: 238, y: 238, width: 548, height: 548)
        let arm: CGFloat = 86
        ctx.setStrokeColor(bracket)
        ctx.setLineWidth(18)
        ctx.setLineCap(.square)
        for (x, y, dx, dy) in [(b.minX, b.minY, 1.0, 1.0), (b.maxX, b.minY, -1.0, 1.0), (b.minX, b.maxY, 1.0, -1.0), (b.maxX, b.maxY, -1.0, -1.0)] {
            ctx.move(to: CGPoint(x: x, y: y + dy * arm))
            ctx.addLine(to: CGPoint(x: x, y: y))
            ctx.addLine(to: CGPoint(x: x + dx * arm, y: y))
        }
        ctx.strokePath()
    }

    // The droid: a rounded head with two pill eyes and an antenna.
    ctx.saveGState()
    let zoom: CGFloat = detailed ? 1 : 1.32
    // Centre the glyph (head plus antenna) on the icon, then zoom about that centre.
    ctx.translateBy(x: 512, y: 512)
    ctx.scaleBy(x: zoom, y: zoom)
    ctx.translateBy(x: -512, y: -535)
    let stroke = max(detailed ? 34 : 44, minStroke / zoom)
    let head = CGRect(x: 312, y: 340, width: 400, height: 270)
    ctx.addPath(CGPath(roundedRect: head, cornerWidth: 96, cornerHeight: 96, transform: nil))
    ctx.setStrokeColor(ink)
    ctx.setLineWidth(stroke)
    ctx.strokePath()
    ctx.setFillColor(ink)
    let eyeW: CGFloat = detailed ? 50 : 64, eyeH: CGFloat = detailed ? 92 : 104
    for cx in [438.0, 586.0] as [CGFloat] {
        let eye = CGRect(x: cx - eyeW / 2, y: 475 - eyeH / 2, width: eyeW, height: eyeH)
        ctx.addPath(CGPath(roundedRect: eye, cornerWidth: eyeW / 2, cornerHeight: eyeW / 2, transform: nil))
    }
    ctx.fillPath()
    ctx.setLineCap(.round)
    ctx.move(to: CGPoint(x: 512, y: head.maxY + stroke / 2))
    ctx.addLine(to: CGPoint(x: 512, y: detailed ? 690 : 680))
    ctx.strokePath()
    let tip: CGFloat = detailed ? 30 : 38
    ctx.fillEllipse(in: CGRect(x: 512 - tip, y: (detailed ? 700 : 690) - tip, width: tip * 2, height: tip * 2))
    if detailed {
        // Ears.
        for x in [head.minX - 44, head.maxX + 14] as [CGFloat] {
            ctx.addPath(CGPath(roundedRect: CGRect(x: x, y: 430, width: 30, height: 90), cornerWidth: 10, cornerHeight: 10, transform: nil))
        }
        ctx.fillPath()
    }
    ctx.restoreGState()

    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
for px in [16, 32, 64, 128, 256, 512, 1024] {
    try! render(px).write(to: dir.appendingPathComponent("icon_\(px).png"))
}
SWIFT

swift "$work/icon.swift" "$work" >/dev/null
set_icon() { cp "$work/icon_$1.png" "$work/AppIcon.iconset/$2.png"; }
set_icon 16 icon_16x16;     set_icon 32 icon_16x16@2x
set_icon 32 icon_32x32;     set_icon 64 icon_32x32@2x
set_icon 128 icon_128x128;  set_icon 256 icon_128x128@2x
set_icon 256 icon_256x256;  set_icon 512 icon_256x256@2x
set_icon 512 icon_512x512;  set_icon 1024 icon_512x512@2x
mkdir -p "$(dirname "$out")"
iconutil -c icns "$work/AppIcon.iconset" -o "$out"
[[ -n "$preview" ]] && cp "$work/icon_1024.png" "$preview"
echo "✓ Icon written to $out"
