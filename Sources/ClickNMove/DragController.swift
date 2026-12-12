import CoreGraphics

/// Owns a drag session: starts it on Force Click and consumes mouse events until release.
@MainActor
final class DragController {
    private struct Session {
        let window: AXWindow
        let cursorStart: CGPoint

        func origin(for cursor: CGPoint) -> CGPoint {
            CGPoint(x: window.origin.x + cursor.x - cursorStart.x,
                    y: window.origin.y + cursor.y - cursorStart.y)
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
    private var session: Session?
    private var press: Press?
    /// Last cursor position seen by the event tap. `CGEvent(source: nil).location` goes
    /// stale after a drag whose events were swallowed, and on a trackpad the next press
    /// can start there without any mouse-moved event in between.
    private var cursor: CGPoint?

    var isEnabled = true {
        didSet { if !isEnabled { session = nil } }
    }

    func forceClickDetected() {
        guard isEnabled, session == nil, Self.isButtonDown,
              let cursor = cursor ?? CGEvent(source: nil)?.location,
              // Pick the window that was pressed, even if the cursor has drifted off it since.
              let window = AXWindow.at(press?.location ?? cursor)
        else { return }
        session = Session(window: window, cursorStart: cursor)
        releaseClick(in: window)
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
            mover.move(session.window, to: session.origin(for: location))
            return true
        case .leftMouseUp, .rightMouseUp:
            mover.move(session.window, to: session.origin(for: location))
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
