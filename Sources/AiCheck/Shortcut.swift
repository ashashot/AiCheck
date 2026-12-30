import AppKit
import Carbon.HIToolbox

struct Shortcut: Codable, Equatable {
    let keyCode: UInt16
    private let modifierBits: UInt

    static let standard = Shortcut(keyCode: UInt16(kVK_ANSI_F), modifiers: [.control, .option])

    init(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
        self.keyCode = keyCode
        modifierBits = modifiers.intersection([.control, .option, .shift, .command]).rawValue
    }

    /// Nil when the shortcut would take over typing or a basic command.
    init?(event: NSEvent) {
        self.init(keyCode: event.keyCode, modifiers: event.modifierFlags)
        guard isAllowed else { return nil }
    }

    /// A global shortcut hides the same keys from every app, so ⌘C would disable copying, also for
    /// AiCheck itself. Two modifiers keep clear of those commands.
    var isAllowed: Bool {
        let held = [NSEvent.ModifierFlags.control, .option, .shift, .command].filter(modifiers.contains)
        return held.count >= 2 && held != [.shift, .command]
    }

    var modifiers: NSEvent.ModifierFlags { .init(rawValue: modifierBits) }

    var carbonModifiers: UInt32 {
        let pairs: [(NSEvent.ModifierFlags, Int)] = [
            (.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey),
        ]
        return pairs.reduce(0) { modifiers.contains($1.0) ? $0 | UInt32($1.1) : $0 }
    }

    var title: String {
        let symbols: [(NSEvent.ModifierFlags, String)] = [
            (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"),
        ]
        return symbols.filter { modifiers.contains($0.0) }.map(\.1).joined() + keyName
    }

    private var keyName: String {
        let special: [Int: String] = [
            kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
            kVK_Escape: "⎋", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
            kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        ]
        return special[Int(keyCode)] ?? printedCharacter ?? "Key \(keyCode)"
    }

    /// The Latin letter on the key, also while a Cyrillic or other non-Latin layout is active.
    private var printedCharacter: String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let layout = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        var deadKeys: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = layout.withUnsafeBytes { bytes in
            UCKeyTranslate(
                bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress, keyCode, UInt16(kUCKeyActionDisplay), 0,
                UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys,
                characters.count, &length, &characters
            )
        }
        guard status == noErr, length > 0 else { return nil }
        return String(utf16CodeUnits: characters, count: length).uppercased()
    }
}

/// The system-wide shortcut. Carbon is still the only API for one that needs no extra permission.
@Observable
final class GlobalShortcut {
    /// False when macOS refused the shortcut, usually because another app owns it.
    private(set) var isRegistered = false

    @ObservationIgnored var action: () -> Void = {}
    @ObservationIgnored private var hotKey: EventHotKeyRef?

    init() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, _, context in
            let shortcut = Unmanaged<GlobalShortcut>.fromOpaque(context!).takeUnretainedValue()
            MainActor.assumeIsolated { shortcut.action() }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), nil)
    }

    func register(_ shortcut: Shortcut) {
        unregister()
        let id = EventHotKeyID(signature: OSType(0x4149_434B), id: 1) // "AICK"
        let status = RegisterEventHotKey(
            UInt32(shortcut.keyCode), shortcut.carbonModifiers, id, GetEventDispatcherTarget(), 0, &hotKey
        )
        isRegistered = status == noErr
    }

    func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
    }
}
