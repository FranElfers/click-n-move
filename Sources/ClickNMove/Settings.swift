import CoreGraphics
import Foundation

/// Key held during a Force Click to resize instead of move.
enum ResizeModifier: String, CaseIterable {
    case option, command, control, shift

    var flag: CGEventFlags {
        switch self {
        case .option: .maskAlternate
        case .command: .maskCommand
        case .control: .maskControl
        case .shift: .maskShift
        }
    }

    var title: String {
        switch self {
        case .option: String(localized: "⌥ Option")
        case .command: String(localized: "⌘ Command")
        case .control: String(localized: "⌃ Control")
        case .shift: String(localized: "⇧ Shift")
        }
    }
}

/// User preferences, persisted in `UserDefaults`.
@MainActor
final class Settings {
    /// Fixed Force Click threshold: the cap macOS uses for slow presses
    /// (measured with scripts/forcecurve.swift). Firm presses fire earlier.
    let threshold: Float = 575

    private enum Key {
        static let enabled = "enabled"
        static let fingerCount = "fingerCount"
        static let resizeModifier = "resizeModifier"
        static let showsPressure = "showsPressure"
    }

    private let defaults: UserDefaults
    var onChange: (() -> Void)?

    var isEnabled: Bool {
        didSet { defaults.set(isEnabled, forKey: Key.enabled); onChange?() }
    }

    /// 1 or 2 fingers.
    var fingerCount: Int {
        didSet { defaults.set(fingerCount, forKey: Key.fingerCount); onChange?() }
    }

    var resizeModifier: ResizeModifier {
        didSet { defaults.set(resizeModifier.rawValue, forKey: Key.resizeModifier); onChange?() }
    }

    /// Pressure ring around the cursor while dragging.
    var showsPressure: Bool {
        didSet { defaults.set(showsPressure, forKey: Key.showsPressure); onChange?() }
    }

    init(defaults: UserDefaults = .standard) {
        defaults.register(defaults: [
            Key.enabled: true,
            Key.fingerCount: 1,
            Key.resizeModifier: ResizeModifier.option.rawValue,
            Key.showsPressure: true,
        ])
        self.defaults = defaults
        isEnabled = defaults.bool(forKey: Key.enabled)
        fingerCount = defaults.integer(forKey: Key.fingerCount) == 2 ? 2 : 1
        defaults.removeObject(forKey: "threshold")  // was user-adjustable
        showsPressure = defaults.bool(forKey: Key.showsPressure)
        resizeModifier = defaults.string(forKey: Key.resizeModifier).flatMap(ResizeModifier.init) ?? .option
    }

    var touchConfig: TouchMonitor.Config {
        TouchMonitor.Config(fingerCount: fingerCount, threshold: threshold)
    }
}
