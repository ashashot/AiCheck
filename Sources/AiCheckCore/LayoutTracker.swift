import Foundation

/// A key that types a character, whatever the layout makes of it.
public struct Keystroke: Hashable, Sendable {
    public let code: UInt16
    public let shift: Bool
    public let capsLock: Bool

    public init(code: UInt16, shift: Bool = false, capsLock: Bool = false) {
        self.code = code
        self.shift = shift
        self.capsLock = capsLock
    }
}

public struct KeyboardLayout: Equatable, Sendable {
    public let id: String
    /// Of the language it is made for, such as "ru".
    public let language: String
    private let characters: [Keystroke: String]

    public init(id: String, language: String, characters: [Keystroke: String]) {
        self.id = id
        self.language = language
        self.characters = characters
    }

    public func text(_ keys: some Sequence<Keystroke>) -> String? {
        var text = ""
        for key in keys {
            guard let character = characters[key] else { return nil }
            text += character
        }
        return text
    }

    public static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}

/// What the tracker needs to know about a language.
public protocol WordList {
    func contains(_ word: String, language: String) -> Bool
    /// Whether some word starts like this.
    func hasWord(startingWith prefix: String, language: String) -> Bool
}

/// Follows the word being typed and notices when it makes sense only in another keyboard layout:
/// "ghbdtn" is no English word, but the same keys give "привет". Knows nothing about the system,
/// and keeps no more than the current word and a few short ones before it.
public struct LayoutTracker {
    public struct Fix: Equatable, Sendable {
        public let typed: String
        public let keys: [Keystroke]
        public let layout: KeyboardLayout
        public let corrected: String
    }

    private enum Verdict {
        /// Also when the word is unknown in every layout, like a name.
        case fine
        /// Too short to tell: "vs" may be "мы". The next word decides.
        case unclear(KeyboardLayout)
        case wrong(KeyboardLayout)
    }

    public private(set) var word: [Keystroke] = []
    /// Short unclear words before the current one, with their spaces.
    private var unclear: [Keystroke] = []
    private var unclearLayout: KeyboardLayout?

    public init() {}

    /// The text around the cursor is no longer what was typed.
    public mutating func reset() {
        word = []
        forgetUnclear()
    }

    public mutating func type(_ key: Keystroke) { word.append(key) }

    public mutating func deleteBackward() {
        if word.isEmpty { forgetUnclear() } else { word.removeLast() }
    }

    /// Call before the space or line break is typed. `space` is nil for a line break.
    public mutating func endWord(
        space: Keystroke?, layout: KeyboardLayout, others: [KeyboardLayout], words: some WordList, exceptions: Set<String>
    ) -> Fix? {
        defer { word = [] }
        switch verdict(layout, others, words, exceptions) {
        case .fine:
            forgetUnclear()
        case .unclear(let other):
            guard let space, unclearLayout == nil || unclearLayout == other else {
                forgetUnclear()
                break
            }
            unclear += word + [space]
            unclearLayout = other
        case .wrong(let other):
            let keys = (unclearLayout == other ? unclear : []) + word
            forgetUnclear()
            guard let typed = layout.text(keys), let corrected = other.text(keys) else { return nil }
            return Fix(typed: typed, keys: keys, layout: other, corrected: corrected)
        }
        return nil
    }

    /// An early guess in the middle of a word. Less certain than `endWord`, so good for a hint only.
    public func seemsWrong(
        layout: KeyboardLayout, others: [KeyboardLayout], words: some WordList, exceptions: Set<String>
    ) -> Bool {
        guard (4...6).contains(word.count), let typed = layout.text(word), !exceptions.contains(typed.lowercased()) else { return false }
        return others.contains { seemsWrong(word, layout, $0, words) }
    }

    private func seemsWrong(_ start: [Keystroke], _ layout: KeyboardLayout, _ other: KeyboardLayout, _ words: some WordList) -> Bool {
        guard let typed = layout.text(start)?.lowercased(), let converted = other.text(start)?.lowercased(),
              converted.allSatisfy(\.isLetter)
        else { return false }
        return !words.contains(typed, language: layout.language)
            && words.hasWord(startingWith: converted, language: other.language)
            && !(typed.allSatisfy(\.isLetter) && words.hasWord(startingWith: typed, language: layout.language))
    }

    private mutating func forgetUnclear() {
        unclear = []
        unclearLayout = nil
    }

    private func verdict(
        _ layout: KeyboardLayout, _ others: [KeyboardLayout], _ words: some WordList, _ exceptions: Set<String>
    ) -> Verdict {
        guard !word.isEmpty, let typed = layout.text(word), !exceptions.contains(Self.core(of: typed).lowercased()) else { return .fine }
        for other in others {
            guard let converted = other.text(word), converted != typed, Self.isWord(converted, other, words) else { continue }
            let length = Self.core(of: converted).count
            if length <= 2 { return .unclear(other) }
            if !Self.isWord(typed, layout, words) { return .wrong(other) }
            // "her" is "рук" on the same keys, and both are words.
            if length == 3 { return .unclear(other) }
        }
        // A word with a typo is in no dictionary, but its beginning still gives it away.
        if word.count >= 5, !Self.isWord(typed, layout, words),
           let other = others.first(where: { seemsWrong(Array(word.prefix(4)), layout, $0, words) }) {
            return .wrong(other)
        }
        return .fine
    }

    /// Whether it reads like a word with the usual punctuation around it. "to\" doesn't: those are the keys of "ещё".
    private static func isWord(_ text: String, _ layout: KeyboardLayout, _ words: some WordList) -> Bool {
        let core = core(of: text)
        guard !core.isEmpty, core.allSatisfy({ $0.isLetter || $0 == "-" || $0 == "'" || $0 == "’" }),
              let range = text.range(of: core),
              text[..<range.lowerBound].allSatisfy({ "(\"'«“".contains($0) }),
              text[range.upperBound...].allSatisfy({ ")\"'»”.,;:!?…".contains($0) })
        else { return false }
        return words.contains(core, language: layout.language) || words.contains(core.lowercased(), language: layout.language)
    }

    public static func core(of text: String) -> String {
        String(text.drop { !$0.isLetter }.reversed().drop { !$0.isLetter }.reversed())
    }
}
