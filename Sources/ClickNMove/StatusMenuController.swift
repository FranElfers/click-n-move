import AppKit
import ServiceManagement

/// Menu bar item: finger count, resize modifier, pause and quit.
@MainActor
final class StatusMenuController: NSObject {
    private let settings: Settings
    private let isTrusted: () -> Bool

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private let oneFingerItem = NSMenuItem(title: String(localized: "1 finger"), action: #selector(selectFingers), keyEquivalent: "1")
    private let twoFingersItem = NSMenuItem(title: String(localized: "2 fingers"), action: #selector(selectFingers), keyEquivalent: "2")
    private let resizeMenu = NSMenu()
    private let pressureItem = NSMenuItem(title: String(localized: "Show pressure while dragging"), action: #selector(togglePressure), keyEquivalent: "")
    private let loginItem = NSMenuItem(title: String(localized: "Open at login"), action: #selector(toggleLogin), keyEquivalent: "")
    private let enabledItem = NSMenuItem(title: String(localized: "Enabled"), action: #selector(toggleEnabled), keyEquivalent: "e")
    private let accessibilityItem = NSMenuItem(title: "", action: #selector(openAccessibilitySettings), keyEquivalent: "")

    init(settings: Settings, isTrusted: @escaping () -> Bool) {
        self.settings = settings
        self.isTrusted = isTrusted
        super.init()
        buildMenu()
        refresh()
    }

    private func buildMenu() {
        menu.autoenablesItems = false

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
        let resizeItem = NSMenuItem(title: String(localized: "Resize with"), action: nil, keyEquivalent: "")
        resizeItem.submenu = resizeMenu
        menu.addItem(resizeItem)
        menu.addItem(pressureItem)
        menu.addItem(.separator())

        menu.addItem(enabledItem)
        menu.addItem(loginItem)
        menu.addItem(accessibilityItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: String(localized: "Quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        for item in [oneFingerItem, twoFingersItem, pressureItem, enabledItem, loginItem, accessibilityItem] {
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
        pressureItem.state = settings.showsPressure ? .on : .off
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        oneFingerItem.state = settings.fingerCount == 1 ? .on : .off
        twoFingersItem.state = settings.fingerCount == 2 ? .on : .off
        for item in resizeMenu.items {
            item.state = item.representedObject as? String == settings.resizeModifier.rawValue ? .on : .off
        }
        accessibilityItem.title = trusted ? String(localized: "Accessibility: granted") : String(localized: "Grant Accessibility…")
        accessibilityItem.isEnabled = !trusted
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

    @objc private func togglePressure() {
        settings.showsPressure.toggle()
        refresh()
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            Log.app.error("Login item: \(error.localizedDescription, privacy: .public)")
        }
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
