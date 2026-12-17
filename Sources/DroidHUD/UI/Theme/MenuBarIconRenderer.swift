#if os(macOS)
import AppKit
import DroidHUDCore

/// Draws the menu bar droid: a rounded head with a visor, an antenna, and per-state extras
/// (orbiting satellite while working, a halo while it needs you, sparkles when one finishes).
enum MenuBarIconRenderer {
    static func image(_ f: MenuBarFrame, tint: NSColor, size: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
            let ink: NSColor = f.tinted ? tint : .black
            let c = CGPoint(x: rect.midX, y: rect.midY + 1)
            ink.withAlphaComponent(f.alpha).setStroke()
            ink.withAlphaComponent(f.alpha).setFill()

            if f.halo > 0, f.haloOpacity > 0 {
                let r = rect.width * f.halo
                let halo = NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
                halo.lineWidth = 1.2
                ink.withAlphaComponent(f.alpha * f.haloOpacity).setStroke()
                halo.stroke()
                ink.withAlphaComponent(f.alpha).setStroke()
            }

            // Head.
            let head = NSRect(x: c.x - 5.5, y: c.y - 4, width: 11, height: 9)
            let headPath = NSBezierPath(roundedRect: head, xRadius: 3, yRadius: 3)
            headPath.lineWidth = 1.4
            if f.dashedOutline { headPath.setLineDash([1.6, 1.4], count: 2, phase: 0) }
            headPath.stroke()

            // Antenna.
            let antenna = NSBezierPath()
            antenna.move(to: CGPoint(x: c.x, y: head.minY))
            antenna.line(to: CGPoint(x: c.x, y: head.minY - 2.5))
            antenna.lineWidth = 1.2
            antenna.stroke()
            NSBezierPath(ovalIn: NSRect(x: c.x - 1.2, y: head.minY - 4.4, width: 2.4, height: 2.4)).fill()

            // Visor with a scanning eye.
            let visor = NSRect(x: head.minX + 2.2, y: c.y - 1.2, width: head.width - 4.4, height: 2.6)
            NSBezierPath(roundedRect: visor, xRadius: 1.3, yRadius: 1.3).fill()
            if f.orbitAngle != nil || f.sparkle > 0 {
                let ex = visor.minX + 1.3 + (visor.width - 2.6) * f.visorOffset
                NSColor.clear.setFill()
                let eye = NSBezierPath(ovalIn: NSRect(x: ex - 1.1, y: visor.midY - 1.1, width: 2.2, height: 2.2))
                NSGraphicsContext.current?.compositingOperation = .clear
                eye.fill()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                ink.withAlphaComponent(f.alpha).setFill()
            }

            if let angle = f.orbitAngle {
                let r: CGFloat = 7.6
                let a = angle * .pi / 180
                let p = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
                NSBezierPath(ovalIn: NSRect(x: p.x - 1.3, y: p.y - 1.3, width: 2.6, height: 2.6)).fill()
            }

            if f.sparkle > 0 {
                let rays = NSBezierPath()
                for i in 0..<8 {
                    let a = Double(i) * .pi / 4
                    let inner = 6.5, outer = 6.5 + 2.4 * f.sparkle
                    rays.move(to: CGPoint(x: c.x + inner * cos(a), y: c.y + inner * sin(a)))
                    rays.line(to: CGPoint(x: c.x + outer * cos(a), y: c.y + outer * sin(a)))
                }
                rays.lineWidth = 1.1
                rays.lineCapStyle = .round
                rays.stroke()
            }

            if f.showsZ {
                let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 6.5, weight: .heavy),
                                                            .foregroundColor: ink.withAlphaComponent(f.alpha)]
                NSAttributedString(string: "z", attributes: attrs).draw(at: CGPoint(x: rect.maxX - 4.5, y: rect.minY - 0.5))
            }
            return true
        }
        image.isTemplate = !f.tinted
        return image
    }
}

/// Runs the menu bar icon's frames. It only ticks while the state is animated and motion is on.
@MainActor
final class MenuBarIconAnimator {
    private weak var button: NSStatusBarButton?
    private var timer: Timer?
    private var state: MenuBarIconState?
    private var stateStart = Date()
    private var motion: MotionLevel = .full
    private var tint: NSColor = .systemOrange

    init(button: NSStatusBarButton?) {
        self.button = button
    }

    func update(state: MenuBarIconState, motion: MotionLevel, tint: NSColor) {
        if state != self.state {
            self.state = state
            stateStart = Date()
        }
        self.motion = motion
        self.tint = tint
        button?.setAccessibilityLabel(state.accessibilityLabel)
        draw()
        let wantsTimer = state.isAnimated && motion != .off
        if wantsTimer, timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 1 / MenuBarIcon.framesPerSecond, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.draw() }
            }
        } else if !wantsTimer, let t = timer {
            t.invalidate()
            timer = nil
        }
    }

    private func draw() {
        guard let button, let state else { return }
        let f = MenuBarIcon.frame(state, time: Date().timeIntervalSince(stateStart), motion: motion)
        button.image = MenuBarIconRenderer.image(f, tint: tint)
    }
}
#endif
