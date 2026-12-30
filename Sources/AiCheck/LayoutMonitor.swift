import AiCheckCore
import AiCheckOffline
import AppKit
import Carbon.HIToolbox

/// Watches typing for words in the wrong keyboard layout, and signals or fixes them.
///
/// It sees key presses, so it keeps as little as it can: the current word, a few short ones before it, and
/// what was typed since the last fix, in memory only. macOS hides password fields from it.
final class LayoutMonitor {
    /// The macOS dictionaries, plus the slang the built-in correction knows.
    private struct Dictionaries: WordList {
        func contains(_ word: String, language: String) -> Bool {
            NSSpellChecker.shared.checkSpelling(
                of: word, startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil
            ).length == 0 || (language == "ru" && RussianCorrector.isSlang(word))
        }

        func hasWord(startingWith prefix: String, language: String) -> Bool {
            NSSpellChecker.shared.completions(
                forPartialWordRange: NSRange(location: 0, length: prefix.utf16.count), in: prefix,
                language: language, inSpellDocumentWithTag: 0
            )?.isEmpty == false
        }
    }

    /// Abbreviations that happen to be Russian words on the same keys: "len" is "дут".
    private static let abbreviations: Set = ["ceo", "ctx", "dst", "gen", "htp", "kbd", "len", "notnull"]

    private let settings: AppSettings
    private let words = Dictionaries()
    private var layouts: [KeyboardLayout] = []
    private var layout: KeyboardLayout?
    private var tracker = LayoutTracker()
    private var hasSignaled = false
    private var tap: CFMachPort?
    private var retrying: Task<Void, Never>?

    /// The last fix and the keys typed after it, so that it can be taken back.
    private var lastFix: (fix: LayoutTracker.Fix, from: KeyboardLayout)?
    private var typedAfterFix: [(key: Keystroke, text: String)] = []

    var canRevert: Bool { lastFix != nil }

    init(settings: AppSettings) {
        self.settings = settings
        let center = DistributedNotificationCenter.default()
        for name in [kTISNotifySelectedKeyboardInputSourceChanged!, kTISNotifyEnabledKeyboardInputSourcesChanged!] {
            center.addObserver(
                self, selector: #selector(inputSourceChanged), name: .init(name as String), object: nil,
                suspensionBehavior: .deliverImmediately
            )
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(appChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil
        )
    }

    /// Starts or stops watching, as the settings say.
    func update() {
        retrying?.cancel()
        guard settings.layoutHelp != .off else { return stop() }
        guard tap == nil else { return }
        loadLayouts()
        if !start() {
            // Not allowed yet, and macOS doesn't tell when that changes.
            retrying = Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { self?.update() }
            }
        }
    }

    // MARK: Watching

    private func start() -> Bool {
        let types: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown]
        // Only a tap that may change events can put the fix in front of the space being typed.
        tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: types.reduce(0) { $0 | 1 << $1.rawValue },
            callback: { proxy, type, event, context in
                nonisolated(unsafe) let event = event, proxy = proxy
                let monitor = Unmanaged<LayoutMonitor>.fromOpaque(context!).takeUnretainedValue()
                MainActor.assumeIsolated { monitor.handle(type, event, proxy) }
                return Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        )
        guard let tap else { return false }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        // The first look into a dictionary is slow; don't let it delay a key press.
        for layout in layouts { _ = words.hasWord(startingWith: layout.language == "ru" ? "прив" : "hell", language: layout.language) }
        return true
    }

    private func stop() {
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        forget()
    }

    /// The text before the cursor is no longer known.
    private func forget() {
        tracker.reset()
        forgetFix()
    }

    func forgetFix() {
        lastFix = nil
        typedAfterFix = []
    }

    private func loadLayouts() {
        layouts = InputSources.layouts()
        let id = InputSources.currentID()
        layout = layouts.first { $0.id == id }
    }

    @objc private func inputSourceChanged() {
        // Also comes after our own switch, which changes nothing for the tracker.
        guard tap != nil, InputSources.currentID() != layout?.id || InputSources.layouts() != layouts else { return }
        loadLayouts()
        tracker.reset()
        hasSignaled = false
    }

    @objc private func appChanged() {
        forget()
        hasSignaled = false
    }

    private func handle(_ type: CGEventType, _ event: CGEvent, _ proxy: CGEventTapProxy) {
        guard type == .keyDown else {
            // macOS turns a tap off when the Mac was too busy to answer in time.
            if type == .tapDisabledByTimeout, let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return forget()
        }
        guard event.getIntegerValueField(.eventSourceUserData) != SelectionBridge.eventMark else { return }
        guard let layout, !IsSecureEventInputEnabled() else { return forget() }

        let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let modifiers = NSEvent.ModifierFlags(rawValue: UInt(event.flags.rawValue))
        // Pressing it twice takes a fix back, so it must not count as an edit.
        if Shortcut(keyCode: code, modifiers: modifiers) == settings.shortcut { return }
        guard modifiers.isDisjoint(with: [.command, .control, .option]) else { return forget() }

        let key = Keystroke(code: code, shift: modifiers.contains(.shift), capsLock: modifiers.contains(.capsLock))
        switch Int(code) {
        case kVK_Delete:
            tracker.deleteBackward()
            if typedAfterFix.popLast() == nil { forgetFix() }
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Tab:
            endWord(space: nil, layout, proxy)
            forget()
            hasSignaled = false
        case kVK_Space:
            endWord(space: key, layout, proxy)
            remember(key, " ")
        default:
            guard let text = layout.text([key]) else { return forget() }
            tracker.type(key)
            remember(key, text)
            if onlySignals, !hasSignaled,
               tracker.seemsWrong(layout: layout, others: others(than: layout), words: words, exceptions: exceptions) {
                signal()
            }
        }
    }

    private var onlySignals: Bool {
        settings.layoutHelp == .signal
            || settings.signalOnlyApps.contains(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "")
    }

    private var exceptions: Set<String> { Self.abbreviations.union(settings.layoutExceptions) }

    private func others(than layout: KeyboardLayout) -> [KeyboardLayout] { layouts.filter { $0 != layout } }

    private func remember(_ key: Keystroke, _ text: String) {
        guard lastFix != nil else { return }
        typedAfterFix.append((key, text))
        if typedAfterFix.count > 200 { forgetFix() }
    }

    // MARK: Acting

    private func endWord(space: Keystroke?, _ layout: KeyboardLayout, _ proxy: CGEventTapProxy) {
        let fix = tracker.endWord(
            space: space, layout: layout, others: others(than: layout), words: words, exceptions: exceptions
        )
        guard let fix else { return }
        guard !onlySignals else {
            if !hasSignaled { signal() }
            return
        }
        // Put in front of the space or line break that ended the word, and of everything typed after it.
        replace(fix.typed.count, with: zip(fix.keys, fix.corrected).map { ($0, String($1)) }) { $0.tapPostEvent(proxy) }
        switchTo(fix.layout)
        lastFix = (fix, layout)
        typedAfterFix = []
    }

    private func signal() {
        hasSignaled = true
        NSSound(named: "Funk")?.play()
    }

    /// Puts back what was typed before the last fix and never changes that word again.
    func revertLastFix() -> Bool {
        guard let (fix, layout) = lastFix else { return false }
        let original = zip(fix.keys, fix.typed).map { ($0, String($1)) }
        replace(fix.corrected.count + typedAfterFix.count, with: original + typedAfterFix.map { ($0.key, $0.text) }) {
            $0.post(tap: .cghidEventTap)
        }
        switchTo(layout)
        if let word = fix.typed.split(separator: " ").last { settings.layoutExceptions.insert(LayoutTracker.core(of: String(word)).lowercased()) }
        forget()
        return true
    }

    private func switchTo(_ new: KeyboardLayout) {
        layout = new
        hasSignaled = false
        InputSources.select(new)
    }

    private func replace(_ count: Int, with keys: [(key: Keystroke, text: String)], post: (CGEvent) -> Void) {
        let source = CGEventSource(stateID: .privateState)
        func press(_ code: UInt16, shift: Bool = false, text: String? = nil) {
            for isDown in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: isDown) else { continue }
                event.flags = shift ? .maskShift : []
                // The app may not have noticed the new layout yet, so say which character is meant.
                if let text { event.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16)) }
                event.setIntegerValueField(.eventSourceUserData, value: SelectionBridge.eventMark)
                post(event)
            }
        }
        for _ in 0..<count { press(UInt16(kVK_Delete)) }
        for (key, text) in keys { press(key.code, shift: key.shift, text: text) }
    }
}
