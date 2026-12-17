#!/usr/bin/env bash
# Renders the app icon (a glowing HUD reticle) with the system's Swift, then packs an .icns.
#   scripts/make-icon.sh <output.icns>
set -euo pipefail
out="${1:?usage: make-icon.sh <output.icns>}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

cat > "$work/icon.swift" <<'SWIFT'
import AppKit
let size = CGFloat(Int(CommandLine.arguments[2])!)
let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext
let rect = CGRect(x: 0, y: 0, width: size, height: size)
let inset = size * 0.08
let body = NSBezierPath(roundedRect: rect.insetBy(dx: inset, dy: inset), xRadius: size * 0.2, yRadius: size * 0.2)
NSGradient(colors: [NSColor(red: 0.05, green: 0.06, blue: 0.12, alpha: 1), NSColor(red: 0.16, green: 0.10, blue: 0.32, alpha: 1)])!
    .draw(in: body, angle: -60)
let accent = NSColor(red: 0.49, green: 0.36, blue: 1.0, alpha: 1)
let green = NSColor(red: 0.24, green: 0.86, blue: 0.59, alpha: 1)
ctx.setShadow(offset: .zero, blur: size * 0.05, color: accent.cgColor)
let c = CGPoint(x: size / 2, y: size / 2)
for (i, r) in [0.30, 0.21].enumerated() {
    let ring = NSBezierPath()
    ring.appendArc(withCenter: c, radius: size * CGFloat(r), startAngle: CGFloat(20 + i * 40), endAngle: CGFloat(300 + i * 40))
    ring.lineWidth = size * 0.028
    ring.lineCapStyle = .round
    (i == 0 ? accent : green).setStroke()
    ring.stroke()
}
green.setFill()
NSBezierPath(ovalIn: CGRect(x: c.x - size * 0.06, y: c.y - size * 0.06, width: size * 0.12, height: size * 0.12)).fill()
img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
SWIFT

mkdir -p "$work/AppIcon.iconset"
for s in 16 32 64 128 256 512 1024; do
  swift "$work/icon.swift" "$work/icon_$s.png" "$s" >/dev/null
done
cp "$work/icon_16.png" "$work/AppIcon.iconset/icon_16x16.png"
cp "$work/icon_32.png" "$work/AppIcon.iconset/icon_16x16@2x.png"
cp "$work/icon_32.png" "$work/AppIcon.iconset/icon_32x32.png"
cp "$work/icon_64.png" "$work/AppIcon.iconset/icon_32x32@2x.png"
cp "$work/icon_128.png" "$work/AppIcon.iconset/icon_128x128.png"
cp "$work/icon_256.png" "$work/AppIcon.iconset/icon_128x128@2x.png"
cp "$work/icon_256.png" "$work/AppIcon.iconset/icon_256x256.png"
cp "$work/icon_512.png" "$work/AppIcon.iconset/icon_256x256@2x.png"
cp "$work/icon_512.png" "$work/AppIcon.iconset/icon_512x512.png"
cp "$work/icon_1024.png" "$work/AppIcon.iconset/icon_512x512@2x.png"
iconutil -c icns "$work/AppIcon.iconset" -o "$out"
echo "✓ Icon written to $out"
