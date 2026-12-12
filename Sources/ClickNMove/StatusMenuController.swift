import AppKit

/// Menu bar item: live pressure readout, finger count, pause and quit.
@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate {
    private let settings: Settings
    private let monitor: TouchMonitor?
    private let isTrusted: () -> Bool

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private let readingItem = NSMenuItem()
    private let oneFingerItem = NSMenuItem(title: "1 dedo", action: #selector(selectFingers), keyEquivalent: "1")
    private let twoFingersItem = NSMenuItem(title: "2 dedos", action: #selector(selectFingers), keyEquivalent: "2")
    private let resizeMenu = NSMenu()
    private let enabledItem = NSMenuItem(title: "Activado", action: #selector(toggleEnabled), keyEquivalent: "e")
    private let accessibilityItem = NSMenuItem(title: "", action: #selector(openAccessibilitySettings), keyEquivalent: "")
    private var refreshTimer: Timer?

    private static let readoutFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)

    init(settings: Settings, monitor: TouchMonitor?, isTrusted: @escaping () -> Bool) {
        self.settings = settings
        self.monitor = monitor
        self.isTrusted = isTrusted
        super.init()
        buildMenu()
        refresh()
    }

    private func buildMenu() {
        menu.autoenablesItems = false
        menu.delegate = self

        readingItem.isEnabled = monitor != nil
        menu.addItem(readingItem)
        menu.addItem(.separator())

        oneFingerItem.tag = 1
        twoFingersItem.tag = 2
        menu.addItem(oneFingerItem)
        menu.addItem(twoFingersItem)
        menu.addItem(.separator())

        for modifier in ResizeModifier.allCases {
            let item = NSMenuItem(title: modifier.title, action: #selector(selectResizeModifier), keyEquivalent: "")
            item.representedObject = modifier.rawValue
            item.target = self
            resizeMenu.addItem(item)
        }
        let resizeItem = NSMenuItem(title: "Redimensionar con", action: nil, keyEquivalent: "")
        resizeItem.submenu = resizeMenu
        menu.addItem(resizeItem)
        menu.addItem(.separator())

        menu.addItem(enabledItem)
        menu.addItem(accessibilityItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Salir", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        for item in [oneFingerItem, twoFingersItem, enabledItem, accessibilityItem] {
            item.target = self
        }
        statusItem.menu = menu
    }

    func refresh() {
        let trusted = isTrusted()
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "macwindow.and.cursorarrow", accessibilityDescription: "ClickNMove")
            button.appearsDisabled = !settings.isEnabled || !trusted
        }
        enabledItem.state = settings.isEnabled ? .on : .off
        oneFingerItem.state = settings.fingerCount == 1 ? .on : .off
        twoFingersItem.state = settings.fingerCount == 2 ? .on : .off
        for item in resizeMenu.items {
            item.state = item.representedObject as? String == settings.resizeModifier.rawValue ? .on : .off
        }
        accessibilityItem.title = trusted ? "Accesibilidad: concedida" : "Conceder Accesibilidad…"
        accessibilityItem.isEnabled = !trusted
        updateReading()
    }

    private func updateReading() {
        guard let reading = monitor?.reading else {
            readingItem.title = "MultitouchSupport no disponible"
            return
        }
        let marker = reading.pressure >= settings.threshold ? "●" : "○"
        let text = "\(marker) Presión \(Int(reading.pressure))   pico \(Int(reading.peak))   dedos \(reading.fingerCount)"
        readingItem.attributedTitle = NSAttributedString(string: text, attributes: [.font: Self.readoutFont])
    }

    // MARK: NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        monitor?.resetPeak()
        refresh()
        let timer = Timer(timeInterval: 1.0 / 20.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateReading()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    func menuDidClose(_ menu: NSMenu) {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    // MARK: Actions

    @objc private func selectFingers(_ sender: NSMenuItem) {
        settings.fingerCount = sender.tag
        refresh()
    }

    @objc private func selectResizeModifier(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let modifier = ResizeModifier(rawValue: raw) else { return }
        settings.resizeModifier = modifier
        refresh()
    }

    @objc private func toggleEnabled() {
        settings.isEnabled.toggle()
        refresh()
    }

    @objc private func openAccessibilitySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }
}
