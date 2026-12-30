import AiCheckCore
import AppKit
import Carbon.HIToolbox

/// The keyboard layouts turned on in System Settings.
enum InputSources {
    /// Only layouts for a language macOS can check, one per language.
    static func layouts() -> [KeyboardLayout] {
        let filter = [
            kTISPropertyInputSourceType: kTISTypeKeyboardLayout!, kTISPropertyInputSourceIsSelectCapable: true,
        ] as CFDictionary
        let checked = NSSpellChecker.shared.availableLanguages
        var languages = Set<String>()
        return sources(filter).compactMap(layout).filter { layout in
            checked.contains { $0 == layout.language || $0.hasPrefix(layout.language + "_") }
                && languages.insert(layout.language).inserted
        }
    }

    static func currentID() -> String? {
        TISCopyCurrentKeyboardInputSource().flatMap { property($0.takeRetainedValue(), kTISPropertyInputSourceID) as? String }
    }

    static func select(_ layout: KeyboardLayout) {
        if let source = sources([kTISPropertyInputSourceID: layout.id] as CFDictionary).first { TISSelectInputSource(source) }
    }

    private static func sources(_ filter: CFDictionary) -> [TISInputSource] {
        TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] ?? []
    }

    private static func property(_ source: TISInputSource, _ key: CFString) -> AnyObject? {
        TISGetInputSourceProperty(source, key).map { Unmanaged<AnyObject>.fromOpaque($0).takeUnretainedValue() }
    }

    private static func layout(_ source: TISInputSource) -> KeyboardLayout? {
        guard let id = property(source, kTISPropertyInputSourceID) as? String,
              let language = (property(source, kTISPropertyInputSourceLanguages) as? [String])?.first,
              let data = property(source, kTISPropertyUnicodeKeyLayoutData) as? Data
        else { return nil }
        var characters: [Keystroke: String] = [:]
        data.withUnsafeBytes { bytes in
            let table = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress
            for code in UInt16(0)...UInt16(kVK_ANSI_Grave) {
                for shift in [false, true] {
                    for capsLock in [false, true] {
                        let modifiers = ((shift ? shiftKey : 0) | (capsLock ? alphaLock : 0)) >> 8
                        var deadKeys: UInt32 = 0, length = 0, units = [UniChar](repeating: 0, count: 4)
                        UCKeyTranslate(
                            table, code, UInt16(kUCKeyActionDown), UInt32(modifiers), UInt32(LMGetKbdType()), 0,
                            &deadKeys, units.count, &length, &units
                        )
                        let text = String(utf16CodeUnits: units, count: length)
                        if text.count == 1, !text.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) {
                            characters[Keystroke(code: code, shift: shift, capsLock: capsLock)] = text
                        }
                    }
                }
            }
        }
        return KeyboardLayout(id: id, language: language, characters: characters)
    }
}
