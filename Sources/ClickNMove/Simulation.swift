#if DEBUG
import AppKit

/// Debug-only end-to-end drag rehearsal, driven by synthetic HID events.
///
/// Trigger it with a distributed notification named `dev.franelfers.ClickNMove.simulate`
/// whose object is `"x,y,dx,dy"` (append `,resize` to hold the resize modifier): press at
/// (x, y), jitter, fire a Force Click, drag by (dx, dy), release, then log where the window
/// ended up versus where it should be.
@MainActor
final class Simulation: NSObject {
    private let drag: DragController

    init(drag: DragController) {
        self.drag = drag
        super.init()
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(received), name: .init("dev.franelfers.ClickNMove.simulate"), object: nil
        )
    }

    @objc private func received(_ notification: Notification) {
        let parts = (notification.object as? String)?.split(separator: ",") ?? []
        let values = parts.prefix(4).compactMap { Double($0) }
        guard values.count == 4 else { return }
        let resize = parts.dropFirst(4).first == "resize"
        Task {
            await run(from: CGPoint(x: values[0], y: values[1]), by: CGVector(dx: values[2], dy: values[3]), resize: resize)
        }
    }

    private func run(from start: CGPoint, by delta: CGVector, resize: Bool) async {
        guard let before = ScreenWindow.topmost(at: start) else {
            Log.sim.info("SIM no window at start")
            return
        }
        Log.sim.info("SIM front window id=\(before.id, privacy: .public) bounds=\(before.bounds.debugDescription, privacy: .public)")

        post(.leftMouseDown, at: start)
        try? await Task.sleep(for: .milliseconds(80))
        var cursor = start
        for _ in 0..<3 {  // movement before the force threshold is reached
            cursor.x += 2; cursor.y += 1
            post(.leftMouseDragged, at: cursor)
            try? await Task.sleep(for: .milliseconds(16))
        }
        try? await Task.sleep(for: .milliseconds(60))  // multitouch → main actor latency

        drag.forceClickDetected(modifiers: resize ? drag.resizeModifier : [])
        let cursorAtTrigger = cursor

        let steps = 30
        for step in 1...steps {
            let t = Double(step) / Double(steps)
            post(.leftMouseDragged, at: CGPoint(x: cursorAtTrigger.x + delta.dx * t, y: cursorAtTrigger.y + delta.dy * t))
            try? await Task.sleep(for: .milliseconds(8))
        }
        cursor = CGPoint(x: cursorAtTrigger.x + delta.dx, y: cursorAtTrigger.y + delta.dy)
        post(.leftMouseUp, at: cursor)
        try? await Task.sleep(for: .milliseconds(400))

        let all = ScreenWindow.all()
        let moved = all.first { $0.id == before.id }
        let dx = cursor.x - cursorAtTrigger.x, dy = cursor.y - cursorAtTrigger.y
        var expected = before.bounds.offsetBy(dx: dx, dy: dy)
        if resize {  // assumes the result stays above the minimum size
            let corner = Corner(of: start, in: before.bounds)
            var (minX, maxX, minY, maxY) = (before.bounds.minX, before.bounds.maxX, before.bounds.minY, before.bounds.maxY)
            if corner.left { minX += dx } else { maxX += dx }
            if corner.top { minY += dy } else { maxY += dy }
            expected = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        }
        Log.sim.info("SIM result id=\(before.id, privacy: .public) expected=\(expected.debugDescription, privacy: .public) actual=\((moved?.bounds).debugDescription, privacy: .public)")
        for window in all where window.id != before.id {
            Log.sim.info("SIM other id=\(window.id, privacy: .public) bounds=\(window.bounds.debugDescription, privacy: .public)")
        }
    }

    private func post(_ type: CGEventType, at point: CGPoint) {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
            .post(tap: .cghidEventTap)
    }
}
#endif
