import CoreGraphics

/// Owns a drag session: starts it on Force Click and consumes mouse events until release.
/// Holding the resize modifier resizes from the corner of the pressed quadrant instead.
@MainActor
final class DragController {
    private struct Session {
        let window: AXWindow
        let cursorStart: CGPoint
        /// `nil` moves the window.
        let resizing: Corner?

        static let minimumSize = CGSize(width: 120, height: 80)

        func apply(cursor: CGPoint, with mover: WindowMover) {
            let dx = cursor.x - cursorStart.x
            let dy = cursor.y - cursorStart.y
            let start = window.frame
            guard let corner = resizing else {
                mover.move(window, to: CGPoint(x: start.minX + dx, y: start.minY + dy))
                return
            }
            let min = Self.minimumSize
            var (minX, maxX, minY, maxY) = (start.minX, start.maxX, start.minY, start.maxY)
            if corner.left { minX = Swift.min(minX + dx, maxX - min.width) } else { maxX = Swift.max(maxX + dx, minX + min.width) }
            if corner.top { minY = Swift.min(minY + dy, maxY - min.height) } else { maxY = Swift.max(maxY + dy, minY + min.height) }
            mover.resize(window, to: CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY), dragging: corner)
        }
    }

    /// Where and with which button the current click started.
    private struct Press {
        let location: CGPoint
        let button: CGMouseButton
    }

    /// `NSEventType.pressure`; swallowed while dragging so Force Click doesn't trigger Look Up.
    nonisolated static let pressureEventType: UInt32 = 34

    private let mover = WindowMover()
    private var session: Session? {
        didSet { if session == nil, oldValue != nil { onCursor?(nil) } }
    }
    private var press: Press?
    /// Last cursor position seen by the event tap. `CGEvent(source: nil).location` goes
    /// stale after a drag whose events were swallowed, and on a trackpad the next press
    /// can start there without any mouse-moved event in between.
    private var cursor: CGPoint?

    var isEnabled = true {
        didSet { if !isEnabled { session = nil } }
    }

    /// Reports the cursor (global, top-left origin) while a session runs, and `nil` when it ends.
    var onCursor: ((CGPoint?) -> Void)?

    /// Held during the Force Click to resize instead of move.
    var resizeModifier: CGEventFlags = .maskAlternate

    /// `modifiers` defaults to the live keyboard state; the simulation passes its own.
    func forceClickDetected(modifiers: CGEventFlags = CGEventSource.flagsState(.combinedSessionState)) {
        guard isEnabled, session == nil, Self.isButtonDown,
              let cursor = cursor ?? CGEvent(source: nil)?.location
        else { return }
        // Pick the window that was pressed, even if the cursor has drifted off it since.
        let pressPoint = press?.location ?? cursor
        guard let window = AXWindow.at(pressPoint) else { return }
        let resizing = modifiers.contains(resizeModifier) && window.isResizable
            ? Corner(of: pressPoint, in: window.frame)
            : nil
        session = Session(window: window, cursorStart: cursor, resizing: resizing)
        releaseClick(in: window)
        onCursor?(cursor)
    }

    /// Returns `true` when the event must not reach the app under the cursor.
    func handle(_ type: CGEventType, location: CGPoint) -> Bool {
        if type.rawValue != Self.pressureEventType {
            cursor = location
        }
        switch type {
        case .leftMouseDown:
            press = Press(location: location, button: .left)
            return false
        case .rightMouseDown:
            press = Press(location: location, button: .right)
            return false
        default:
            break
        }

        guard let session else { return false }
        switch type {
        case .leftMouseDragged, .rightMouseDragged:
            session.apply(cursor: location, with: mover)
            onCursor?(location)
            return true
        case .leftMouseUp, .rightMouseUp:
            session.apply(cursor: location, with: mover)
            self.session = nil
            return true
        case .mouseMoved:
            // The button is no longer down: the release was missed, so end quietly.
            self.session = nil
            return false
        default:
            return type.rawValue == Self.pressureEventType
        }
    }

    /// The app already received the mouse-down. Hand it a matching release at the press
    /// point, straight to its process so the cursor doesn't move, so it stops tracking the
    /// click (selecting text, dragging) while the window moves.
    private func releaseClick(in window: AXWindow) {
        guard let press else { return }
        let (dragType, upType): (CGEventType, CGEventType) = press.button == .right
            ? (.rightMouseDragged, .rightMouseUp)
            : (.leftMouseDragged, .leftMouseUp)
        for type in [dragType, upType] {
            guard let event = CGEvent(mouseEventSource: nil, mouseType: type,
                                      mouseCursorPosition: press.location, mouseButton: press.button)
            else { continue }
            event.setIntegerValueField(.mouseEventClickState, value: 1)
            event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(window.id))
            event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(window.id))
            event.postToPid(window.pid)
        }
    }

    private static var isButtonDown: Bool {
        CGEventSource.buttonState(.combinedSessionState, button: .left)
            || CGEventSource.buttonState(.combinedSessionState, button: .right)
    }
}
