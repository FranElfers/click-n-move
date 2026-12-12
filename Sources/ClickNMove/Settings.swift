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
        case .option: "⌥ Opción"
        case .command: "⌘ Comando"
        case .control: "⌃ Control"
        case .shift: "⇧ Mayúsculas"
        }
    }
}

/// User preferences, persisted in `UserDefaults`.
@MainActor
final class Settings {
    static let defaultThreshold: Float = 350

    private enum Key {
        static let enabled = "enabled"
        static let fingerCount = "fingerCount"
        static let threshold = "threshold"
        static let resizeModifier = "resizeModifier"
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

    var threshold: Float {
        didSet { defaults.set(threshold, forKey: Key.threshold); onChange?() }
    }

    var resizeModifier: ResizeModifier {
        didSet { defaults.set(resizeModifier.rawValue, forKey: Key.resizeModifier); onChange?() }
    }

    init(defaults: UserDefaults = .standard) {
        defaults.register(defaults: [
            Key.enabled: true,
            Key.fingerCount: 1,
            Key.threshold: Self.defaultThreshold,
            Key.resizeModifier: ResizeModifier.option.rawValue,
        ])
        self.defaults = defaults
        isEnabled = defaults.bool(forKey: Key.enabled)
        fingerCount = defaults.integer(forKey: Key.fingerCount) == 2 ? 2 : 1
        threshold = defaults.float(forKey: Key.threshold)
        resizeModifier = defaults.string(forKey: Key.resizeModifier).flatMap(ResizeModifier.init) ?? .option
    }

    var touchConfig: TouchMonitor.Config {
        TouchMonitor.Config(fingerCount: fingerCount, threshold: threshold)
    }
}
