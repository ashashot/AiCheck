import AiCheckCore
import AppKit
import Observation
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = AppSettings()
    private let models = ModelAvailability()
    private let shortcut = GlobalShortcut()
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private lazy var layoutMonitor = LayoutMonitor(settings: settings)
    private lazy var controller = CorrectionController(
        settings: settings, layoutMonitor: layoutMonitor
    ) { [weak self] in self?.openSettings() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMainMenu()

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "text.badge.checkmark", accessibilityDescription: "AiCheck")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item

        shortcut.action = { [weak self] in self?.controller.shortcutPressed() }
        keepShortcutRegistered()
        keepLayoutMonitorUpdated()
        if !SelectionBridge.isTrusted { openSettings() }
        if !settings.hasProvider { Task { await suggestProvider() } }
    }

    /// On the first launch, picks a model this Mac already has.
    private func suggestProvider() async {
        await models.refresh()
        guard !settings.hasProvider else { return }
        settings.provider = models.suggestion
    }

    /// Opening the app again from Finder shows Settings, also when the menu bar icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openSettings()
        return false
    }

    private func keepShortcutRegistered() {
        withObservationTracking {
            shortcut.register(settings.shortcut)
        } onChange: { [weak self] in
            // Called just before the change, so wait until it has been made.
            Task { @MainActor in self?.keepShortcutRegistered() }
        }
    }

    private func keepLayoutMonitorUpdated() {
        withObservationTracking {
            _ = settings.layoutHelp
            layoutMonitor.update()
        } onChange: { [weak self] in
            Task { @MainActor in self?.keepLayoutMonitorUpdated() }
        }
    }

    // MARK: Menu bar item

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(.sectionHeader(title: "Select text and press \(settings.shortcut.title)"))
        for preset in Preset.allCases {
            let item = menu.addItem(withTitle: preset.title, action: #selector(choosePreset), keyEquivalent: "")
            item.image = NSImage(systemSymbolName: preset.symbol, accessibilityDescription: nil)
            item.representedObject = preset.rawValue
            item.state = preset == settings.preset ? .on : .off
        }
        menu.addItem(
            withTitle: "Undo Last Correction (\(settings.shortcut.title) twice)",
            action: controller.canUndo ? #selector(undoLastCorrection) : nil, keyEquivalent: ""
        )
        menu.addItem(.separator())
        let popup = menu.addItem(withTitle: "Show Popup Before Replacing", action: #selector(togglePopup), keyEquivalent: "")
        popup.state = settings.showsPopup ? .on : .off
        menu.addItem(withTitle: "AI model: \(settings.modelName)", action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        if Support.donationURL != nil {
            menu.addItem(withTitle: "Support AiCheck", action: #selector(openDonationPage), keyEquivalent: "")
        }
        menu.addItem(withTitle: "Quit AiCheck", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    }

    @objc private func choosePreset(_ item: NSMenuItem) {
        guard let preset = (item.representedObject as? String).flatMap(Preset.init) else { return }
        settings.preset = preset
    }

    @objc private func undoLastCorrection() {
        controller.undoLastCorrection()
    }

    @objc private func togglePopup() {
        settings.showsPopup.toggle()
    }

    @objc private func openDonationPage() {
        Support.openDonationPage()
    }

    // MARK: Windows

    @objc private func openSettings() {
        if settingsWindow == nil {
            let glass = NSGlassEffectView()
            // Denser than plain glass: Settings is all text and must stay readable over any window.
            glass.tintColor = .windowBackgroundColor.withAlphaComponent(0.5)
            glass.contentView = NSHostingView(rootView: SettingsView(settings: settings, models: models, shortcut: shortcut))
            let window = NSWindow(
                // Tall enough to show every section at once, where the screen allows it.
                contentRect: NSRect(x: 0, y: 0, width: 520, height: min(1120, (NSScreen.main?.visibleFrame.height ?? 800) - 40)),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered, defer: false
            )
            window.title = "AiCheck Settings"
            window.titlebarAppearsTransparent = true
            window.isOpaque = false
            window.backgroundColor = .clear
            window.contentView = glass
            window.isReleasedWhenClosed = false
            window.contentMinSize = NSSize(width: 480, height: 400)
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    /// Never visible, but it is what makes ⌘C, ⌘A, ⌘W and ⌘Q work in the app's windows.
    private func makeMainMenu() -> NSMenu {
        let app = NSMenu()
        app.addItem(withTitle: "Quit AiCheck", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")

        let main = NSMenu()
        for submenu in [app, edit, window] {
            main.addItem(withTitle: submenu.title, action: nil, keyEquivalent: "").submenu = submenu
        }
        return main
    }
}
