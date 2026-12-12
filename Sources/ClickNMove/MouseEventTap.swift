import CoreGraphics

/// Session-level event tap that lets the drag controller observe and swallow mouse events.
@MainActor
final class MouseEventTap {
    typealias Handler = @MainActor (CGEventType, CGPoint) -> Bool

    private static let observedTypes: [CGEventType] = [
        .leftMouseDown, .leftMouseDragged, .leftMouseUp,
        .rightMouseDown, .rightMouseDragged, .rightMouseUp, .mouseMoved,
    ]

    private let handler: Handler
    private var port: CFMachPort?
    private var source: CFRunLoopSource?

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    var isRunning: Bool { port != nil }

    /// Fails until the app has been granted Accessibility access.
    @discardableResult
    func start() -> Bool {
        guard port == nil else { return true }
        let mask = Self.observedTypes.reduce(CGEventMask(1) << DragController.pressureEventType) {
            $0 | (CGEventMask(1) << $1.rawValue)
        }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: eventTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.port = port
        self.source = source
        return true
    }

    fileprivate func process(_ type: CGEventType, location: CGPoint) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            Log.app.info("Event tap disabled (\(type.rawValue, privacy: .public)), re-enabling")
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return false
        default:
            return handler(type, location)
        }
    }
}

private func eventTapCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let tap = Unmanaged<MouseEventTap>.fromOpaque(userInfo).takeUnretainedValue()
    let location = event.location
    // The tap's run loop source lives on the main run loop.
    let swallow = MainActor.assumeIsolated { tap.process(type, location: location) }
    return swallow ? nil : Unmanaged.passUnretained(event)
}
