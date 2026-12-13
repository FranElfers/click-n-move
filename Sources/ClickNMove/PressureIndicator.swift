import AppKit
import QuartzCore

/// Ring around the cursor while a window is being dragged. Its arc fills with the
/// current trackpad pressure and its color warns when the press is too light (the
/// click is about to release) or too hard.
@MainActor
final class PressureIndicator {
    /// Pressure shown as a full ring, as a multiple of the Force Click threshold.
    private static let fullScale: Float = 1.5
    /// Below this fraction of the threshold the press is close to releasing.
    private static let lightRatio: Float = 0.3
    /// Above this fraction of the threshold the press is harder than needed.
    private static let hardRatio: Float = 1.2

    private static let size: CGFloat = 64
    private static let radius: CGFloat = 24
    private static let lineWidth: CGFloat = 4

    private let pressure: () -> Float
    private let threshold: Float
    private let panel: NSPanel
    private let container = CALayer()
    private let ring = CAShapeLayer()
    private let track = CAShapeLayer()
    private let thresholdTick = CAShapeLayer()
    private var timer: Timer?
    private var shown: Float = 0

    init(threshold: Float, pressure: @escaping () -> Float) {
        self.threshold = threshold
        self.pressure = pressure

        let frame = NSRect(x: 0, y: 0, width: Self.size, height: Self.size)
        panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let view = NSView(frame: frame)
        view.wantsLayer = true
        panel.contentView = view
        container.frame = frame
        view.layer?.addSublayer(container)

        // Starts at the top and runs clockwise.
        let center = CGPoint(x: Self.size / 2, y: Self.size / 2)
        let path = CGMutablePath()
        path.addArc(center: center, radius: Self.radius, startAngle: .pi / 2, endAngle: .pi / 2 - 2 * .pi, clockwise: true)

        for layer in [track, ring] {
            layer.path = path
            layer.fillColor = nil
            layer.lineWidth = Self.lineWidth
            layer.lineCap = .round
            container.addSublayer(layer)
        }
        track.strokeColor = NSColor.black.withAlphaComponent(0.25).cgColor
        ring.strokeEnd = 0
        ring.shadowColor = NSColor.black.cgColor
        ring.shadowOpacity = 0.35
        ring.shadowRadius = 1.5
        ring.shadowOffset = .zero

        // Marks the Force Click threshold on the ring.
        let angle = CGFloat.pi / 2 - 2 * .pi * CGFloat(1 / Self.fullScale)
        let tick = CGMutablePath()
        tick.move(to: CGPoint(x: center.x + (Self.radius - 5) * cos(angle), y: center.y + (Self.radius - 5) * sin(angle)))
        tick.addLine(to: CGPoint(x: center.x + (Self.radius + 5) * cos(angle), y: center.y + (Self.radius + 5) * sin(angle)))
        thresholdTick.path = tick
        thresholdTick.strokeColor = NSColor.white.withAlphaComponent(0.9).cgColor
        thresholdTick.lineWidth = 2
        thresholdTick.lineCap = .round
        container.addSublayer(thresholdTick)
    }

    /// Follows `cursor` (global, top-left origin); `nil` hides the ring.
    func update(cursor: CGPoint?) {
        guard let cursor else { hide(); return }
        let screenHeight = NSScreen.screens.first?.frame.height ?? 0
        let origin = NSPoint(x: cursor.x - Self.size / 2, y: screenHeight - cursor.y - Self.size / 2)
        panel.setFrameOrigin(origin)
        if timer == nil { show() }
    }

    private func show() {
        shown = pressure()
        render()
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        let pop = CABasicAnimation(keyPath: "transform.scale")
        pop.fromValue = 0.4
        pop.toValue = 1
        pop.duration = 0.18
        pop.timingFunction = CAMediaTimingFunction(name: .easeOut)
        container.add(pop, forKey: "pop")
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
        let panel = panel
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.2; panel.animator().alphaValue = 0 }) {
            MainActor.assumeIsolated {
                if self.timer == nil { panel.orderOut(nil) }
            }
        }
    }

    private func tick() {
        // Ease toward the reading so the ring doesn't jitter frame to frame.
        shown += (pressure() - shown) * 0.35
        render()
    }

    private func render() {
        let ratio = shown / threshold
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.strokeEnd = CGFloat(min(max(ratio / Self.fullScale, 0), 1))
        ring.strokeColor = color(for: ratio).cgColor
        CATransaction.commit()
    }

    private func color(for ratio: Float) -> NSColor {
        if ratio < Self.lightRatio { return .systemOrange }
        if ratio > Self.hardRatio { return .systemRed }
        return .systemGreen
    }
}
