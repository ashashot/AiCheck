import AppKit
import Carbon.HIToolbox

/// Reads and replaces the selection of the frontmost app by pressing ⌘C and ⌘V for the user.
/// It works in every app that can copy and paste, unlike the Accessibility text API, which many
/// browsers and Electron apps support only in part. The clipboard is put back afterwards.
final class SelectionBridge {
    /// True while the clipboard is borrowed; a second operation would lose the user's contents.
    private(set) var isBusy = false

    /// Marks the key presses made here, so `EditMonitor` can tell them from the user's.
    static let eventMark: Int64 = 0x4149_434B // "AICK"

    private let pasteboard = NSPasteboard.general

    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// The section of Privacy & Security that holds the permission. macOS 27.3 moved it out of
    /// Accessibility, which now lists only assistive apps such as screen readers.
    static var accessSectionName: String {
        if #available(macOS 27.3, *) { "System & App Protection Override" } else { "Accessibility" }
    }

    /// Shows the system prompt, which also puts AiCheck among the recent requests in that section.
    static func requestAccess() {
        // The constant is a mutable C global, which Swift 6 doesn't let through.
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    /// Nil when nothing is selected.
    func copySelection() async -> String? {
        isBusy = true
        defer { isBusy = false }

        await waitForModifierRelease()
        // The last moment to stop: once ⌘C is pressed, the clipboard has to be put back.
        guard !Task.isCancelled else { return nil }
        let saved = savedItems()
        let before = pasteboard.changeCount
        press(kVK_ANSI_C)
        // A second press of the shortcut cancels this. Even then give the app a moment to answer ⌘C:
        // a copy that arrives later would replace the user's clipboard for good.
        let pressed = ContinuousClock.now
        _ = await wait(upTo: .milliseconds(800)) {
            self.pasteboard.changeCount != before
                || (Task.isCancelled && ContinuousClock.now - pressed > .milliseconds(300))
        }
        guard pasteboard.changeCount != before else { return nil }
        // Some apps clear the clipboard first and write the text a moment later.
        _ = await wait(upTo: .milliseconds(150)) { self.pasteboard.string(forType: .string) != nil }
        let text = pasteboard.string(forType: .string)
        restore(saved)
        return text?.contains(where: { !$0.isWhitespace }) == true ? text : nil
    }

    /// Returns false when the app could not be brought back; the text is then left on the clipboard.
    func replaceSelection(with text: String, in app: NSRunningApplication?) async -> Bool {
        isBusy = true
        defer { isBusy = false }

        guard await bringToFront(app) else {
            copy(text)
            return false
        }

        await waitForModifierRelease()
        let saved = savedItems()
        copy(text, isTransient: true)
        let written = pasteboard.changeCount
        press(kVK_ANSI_V)
        // Apps read the clipboard when they get to the key press, so give slow ones time.
        await pause(for: .milliseconds(700))
        if pasteboard.changeCount == written { restore(saved) }
        return true
    }

    /// Presses ⌘Z, which also brings back the formatting that the plain-text replacement lost.
    func undo(in app: NSRunningApplication?) async -> Bool {
        isBusy = true
        defer { isBusy = false }

        guard await bringToFront(app) else { return false }
        await waitForModifierRelease()
        press(kVK_ANSI_Z)
        return true
    }

    private func bringToFront(_ app: NSRunningApplication?) async -> Bool {
        guard let app else { return true }
        if !app.isActive { app.activate() }
        return await wait(upTo: .seconds(1)) {
            NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
        }
    }

    func copy(_ text: String) {
        copy(text, isTransient: false)
    }

    private func copy(_ text: String, isTransient: Bool) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        // Asks clipboard managers to leave it out of their history (nspasteboard.org).
        if isTransient { pasteboard.setString("", forType: .init("org.nspasteboard.TransientType")) }
    }

    private func savedItems() -> [NSPasteboardItem] {
        (pasteboard.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
    }

    private func restore(_ items: [NSPasteboardItem]) {
        pasteboard.clearContents()
        if !items.isEmpty { pasteboard.writeObjects(items) }
    }

    /// Keys still held from the shortcut would turn ⌘C into another command.
    /// Asks about each key: the combined modifier flags also remember the ⌘ of our own events.
    private func waitForModifierRelease() async {
        let modifiers = [
            kVK_Command, kVK_RightCommand, kVK_Control, kVK_RightControl,
            kVK_Option, kVK_RightOption, kVK_Shift, kVK_RightShift,
        ]
        _ = await wait(upTo: .seconds(2)) {
            !modifiers.contains { CGEventSource.keyState(.combinedSessionState, key: CGKeyCode($0)) }
        }
    }

    private func press(_ key: Int) {
        let source = CGEventSource(stateID: .privateState)
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(key), keyDown: isDown)
            event?.flags = .maskCommand
            event?.setIntegerValueField(.eventSourceUserData, value: Self.eventMark)
            event?.post(tap: .cghidEventTap)
        }
    }

    private func wait(upTo limit: Duration, until condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + limit
        while !condition() {
            if ContinuousClock.now >= deadline { return false }
            await pause(for: .milliseconds(15))
        }
        return true
    }

    /// Sleeps in a task of its own, so cancelling a correction can't cut short the time an app needs
    /// to use the clipboard.
    private func pause(for duration: Duration) async {
        await Task { try? await Task.sleep(for: duration) }.value
    }
}
