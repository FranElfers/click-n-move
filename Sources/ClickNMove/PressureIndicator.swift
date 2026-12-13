import AppKit
import QuartzCore

/// Liquid Glass arc around the cursor while a window is being dragged. It fills with
/// the current trackpad pressure, and its color warns when the press is too
/// light (the click is about to release) or too hard.
@MainActor
final class PressureIndicator {
    /// Pressure shown as a full ring, as a multiple of the Force Click threshold.
    private static let fullScale: Float = 1.5
    /// Below this fraction of the threshold the press is close to releasing.
    private static let lightRatio: Float = 0.3
    /// Above this fraction of the threshold the press is harder than needed.
    private static let hardRatio: Float = 1.2
    /// Width, in threshold fractions, of the color blend around each limit.
    private static let blend: Float = 0.1

    private static let panelSize: CGFloat = 64
    private static let arcRadius: CGFloat = 24
    private static let lineWidth: CGFloat = 6

    private let pressure: () -> Float
    private let threshold: Float
    private let panel: NSPanel
    /// Glass (or plain color before macOS 26) shown through `ring`.
    private let arc: NSView
    private let ring = CAShapeLayer()
    private var timer: Timer?
    private var shown: Float = 0

    init(threshold: Float, pressure: @escaping () -> Float) {
        self.threshold = threshold
        self.pressure = pressure

        let frame = NSRect(x: 0, y: 0, width: Self.panelSize, height: Self.panelSize)
        panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let root = NSView(frame: frame)
        root.wantsLayer = true
        panel.contentView = root

        // Starts at the top and runs clockwise.
        let center = CGPoint(x: Self.panelSize / 2, y: Self.panelSize / 2)
        let path = CGMutablePath()
        path.addArc(center: center, radius: Self.arcRadius, startAngle: .pi / 2, endAngle: .pi / 2 - 2 * .pi, clockwise: true)

        let track = CAShapeLayer()
        for shape in [track, ring] {
            shape.path = path
            shape.fillColor = nil
            shape.lineWidth = Self.lineWidth
            shape.lineCap = .round
        }
        track.strokeColor = NSColor.white.withAlphaComponent(0.15).cgColor
        track.lineWidth = 1.5
        root.layer?.addSublayer(track)

        ring.strokeColor = NSColor.black.cgColor
        ring.strokeEnd = 0
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView(frame: frame)
            glass.style = .clear
            arc = glass
        } else {
            arc = NSView(frame: frame)
        }
        arc.wantsLayer = true
        arc.layer?.mask = ring
        root.addSubview(arc)
    }

    /// Follows `cursor` (global, top-left origin); `nil` hides the arc.
    func update(cursor: CGPoint?) {
        guard let cursor else { hide(); return }
        let screenHeight = NSScreen.screens.first?.frame.height ?? 0
        let half = Self.panelSize / 2
        panel.setFrameOrigin(NSPoint(x: cursor.x - half, y: screenHeight - cursor.y - half))
        if timer == nil { show() }
    }

    private func show() {
        shown = pressure()
        render()
        panel.alphaValue = 0
        panel.orderFrontRegardless()

        let pop = CASpringAnimation(keyPath: "transform")
        pop.fromValue = scaled(0.5)
        pop.toValue = CATransform3DIdentity
        pop.damping = 14
        pop.stiffness = 260
        pop.duration = pop.settlingDuration
        arc.layer?.add(pop, forKey: "pop")
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; panel.animator().alphaValue = 1 }

        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func hide() {
        guard timer != nil else { return }
        timer?.invalidate()
        timer = nil

        let shrink = CABasicAnimation(keyPath: "transform")
        shrink.toValue = scaled(0.7)
        shrink.duration = 0.2
        shrink.timingFunction = CAMediaTimingFunction(name: .easeIn)
        shrink.fillMode = .forwards
        shrink.isRemovedOnCompletion = false
        arc.layer?.add(shrink, forKey: "pop")

        let panel = panel
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.2; panel.animator().alphaValue = 0 }) {
            MainActor.assumeIsolated {
                if self.timer == nil { panel.orderOut(nil) }
            }
        }
    }

    /// Scales the arc about its center; view-backed layers are anchored at their corner.
    private func scaled(_ factor: CGFloat) -> CATransform3D {
        let c = Self.panelSize / 2
        var t = CATransform3DMakeTranslation(-c, -c, 0)
        t = CATransform3DConcat(t, CATransform3DMakeScale(factor, factor, 1))
        return CATransform3DConcat(t, CATransform3DMakeTranslation(c, c, 0))
    }

    private func tick() {
        // Ease toward the reading so the ring doesn't jitter frame to frame.
        shown += (pressure() - shown) * 0.35
        render()
    }

    private func render() {
        let ratio = shown / threshold
        let color = color(for: ratio)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.strokeEnd = CGFloat(min(max(ratio / Self.fullScale, 0), 1))
        if #available(macOS 26, *), let glass = arc as? NSGlassEffectView {
            glass.tintColor = color.withAlphaComponent(0.7)
        } else {
            arc.layer?.backgroundColor = color.cgColor
        }
        CATransaction.commit()
    }

    /// Orange when too light, green in range, red when too hard, blended at the limits.
    private func color(for ratio: Float) -> NSColor {
        func mix(_ a: NSColor, _ b: NSColor, from edge: Float) -> NSColor {
            let t = (ratio - edge + Self.blend / 2) / Self.blend
            return a.blended(withFraction: CGFloat(min(max(t, 0), 1)), of: b) ?? b
        }
        return ratio < (Self.lightRatio + Self.hardRatio) / 2
            ? mix(.systemOrange, .systemGreen, from: Self.lightRatio)
            : mix(.systemGreen, .systemRed, from: Self.hardRatio)
    }
}
