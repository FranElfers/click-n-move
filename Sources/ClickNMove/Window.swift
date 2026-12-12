import ApplicationServices
import Foundation
import os

/// A movable window found through the Accessibility API.
struct AXWindow: @unchecked Sendable {
    let element: AXUIElement
    let origin: CGPoint
    let id: CGWindowID
    let pid: pid_t

    /// The frontmost window under `point` (global, top-left origin), if it can be moved.
    ///
    /// Z-order comes from WindowServer, not from AX hit-testing: the latter asks the app,
    /// which may answer with stale ordering and pick the window underneath.
    static func at(_ point: CGPoint) -> AXWindow? {
        guard let target = ScreenWindow.topmost(at: point) else { return nil }
        let candidates = elementsAttribute(kAXWindowsAttribute, of: AXUIElementCreateApplication(target.pid))
        let match = candidates.first { windowID(of: $0) == target.id }
            ?? candidates.first { frame(of: $0) == target.bounds }
        guard let window = match,
              isPositionSettable(window),
              let origin = position(of: window)
        else { return nil }
        return AXWindow(element: window, origin: origin, id: target.id, pid: target.pid)
    }

    /// Private but long-stable HIServices call that maps an AX window to its CGWindowID.
    private typealias GetWindowID = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private static let getWindowID: GetWindowID? =
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow")  // RTLD_DEFAULT
            .map { unsafeBitCast($0, to: GetWindowID.self) }

    private static func windowID(of window: AXUIElement) -> CGWindowID? {
        var id: CGWindowID = 0
        guard let getWindowID, getWindowID(window, &id) == .success, id != 0 else { return nil }
        return id
    }

    private static func elementsAttribute(_ name: String, of element: AXUIElement) -> [AXUIElement] {
        guard let value = copyAttribute(name, of: element),
              CFGetTypeID(value) == CFArrayGetTypeID()
        else { return [] }
        return (value as! [AnyObject]).compactMap { item in
            CFGetTypeID(item) == AXUIElementGetTypeID() ? (item as! AXUIElement) : nil
        }
    }

    private static func frame(of window: AXUIElement) -> CGRect? {
        guard let origin = position(of: window),
              let value = copyAttribute(kAXSizeAttribute, of: window),
              CFGetTypeID(value) == AXValueGetTypeID()
        else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(value as! AXValue, .cgSize, &size) ? CGRect(origin: origin, size: size) : nil
    }

    private static func copyAttribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    private static func position(of window: AXUIElement) -> CGPoint? {
        guard let value = copyAttribute(kAXPositionAttribute, of: window),
              CFGetTypeID(value) == AXValueGetTypeID()
        else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(value as! AXValue, .cgPoint, &point) ? point : nil
    }

    private static func isPositionSettable(_ window: AXUIElement) -> Bool {
        var settable: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(window, kAXPositionAttribute as CFString, &settable) == .success
            && settable.boolValue
    }
}

/// A window as WindowServer sees it, in front-to-back order.
struct ScreenWindow {
    let id: CGWindowID
    let pid: pid_t
    let bounds: CGRect

    /// Windows at or above the Dock level (Dock, menu bar, overlays) are never moved.
    private static let maxLayer = Int(CGWindowLevelForKey(.dockWindow))

    /// The frontmost normal window under `point`.
    ///
    /// System overlays such as the Dock's full-screen, click-through window are skipped.
    /// If the click actually landed on one of them (the Dock itself, the menu bar), the
    /// AX hit test reports its process and nothing is moved.
    static func topmost(at point: CGPoint) -> ScreenWindow? {
        var overlayOwners: Set<pid_t> = []
        for (window, layer) in onScreen() where window.bounds.contains(point) {
            if layer >= maxLayer {
                overlayOwners.insert(window.pid)
                continue
            }
            if !overlayOwners.isEmpty, let hit = hitTestPID(at: point), overlayOwners.contains(hit) {
                return nil
            }
            return window
        }
        return nil
    }

    /// Normal-layer windows, front to back.
    static func all() -> [ScreenWindow] {
        onScreen().filter { $0.layer < maxLayer }.map(\.window)
    }

    private static func onScreen() -> [(window: ScreenWindow, layer: Int)] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        let ownPID = getpid()
        return list.compactMap { info in
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID,
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let boundsInfo = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsInfo)
            else { return nil }
            return (ScreenWindow(id: id, pid: pid, bounds: bounds), layer)
        }
    }

    private static func hitTestPID(at point: CGPoint) -> pid_t? {
        var hit: AXUIElement?
        var pid: pid_t = 0
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit) == .success,
              let hit, AXUIElementGetPid(hit, &pid) == .success
        else { return nil }
        return pid
    }
}

/// Moves windows off the main thread, coalescing to the latest requested position
/// so a slow app never makes the drag lag behind the cursor.
final class WindowMover: Sendable {
    private struct Move: @unchecked Sendable {
        let window: AXUIElement
        let origin: CGPoint
    }

    private let queue = DispatchQueue(label: "ClickNMove.WindowMover", qos: .userInteractive)
    private let pending = OSAllocatedUnfairLock<Move?>(initialState: nil)

    func move(_ window: AXWindow, to origin: CGPoint) {
        let move = Move(window: window.element, origin: origin)
        let wasIdle = pending.withLock { pending in
            defer { pending = move }
            return pending == nil
        }
        if wasIdle { queue.async { self.drain() } }
    }

    private func drain() {
        while let move = pending.withLock({ pending in defer { pending = nil }; return pending }) {
            var origin = move.origin
            guard let value = AXValueCreate(.cgPoint, &origin) else { continue }
            AXUIElementSetAttributeValue(move.window, kAXPositionAttribute as CFString, value)
        }
    }
}
