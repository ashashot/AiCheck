import Testing
@testable import AiCheckCore

private struct Words: WordList {
    let known: [String: Set<String>] = [
        "en": ["hello", "vs", "her", "but", "it", "well"],
        "ru": ["привет", "мы", "рук", "ещё", "понял", "тебя", "я", "дут"],
    ]
    func contains(_ word: String, language: String) -> Bool { known[language]!.contains(word) }
    func hasWord(startingWith prefix: String, language: String) -> Bool { known[language]!.contains { $0.hasPrefix(prefix) } }
}

@Suite struct LayoutTrackerTests {
    private static let latin = Array("qwertyuiop[]asdfghjkl;'zxcvbnm,./\\ ")
    private static let cyrillic = Array("йцукенгшщзхъфывапролджэячсмитьбю.ё ")

    private static func layout(_ language: String, _ characters: [Character]) -> KeyboardLayout {
        var keys: [Keystroke: String] = [:]
        for (code, character) in characters.enumerated() {
            keys[Keystroke(code: UInt16(code))] = String(character)
            keys[Keystroke(code: UInt16(code), shift: true)] = character.uppercased()
        }
        return KeyboardLayout(id: language, language: language, characters: keys)
    }
    private let english = layout("en", latin), russian = layout("ru", cyrillic)

    private func key(_ character: Character) -> Keystroke {
        Keystroke(code: UInt16(Self.latin.firstIndex(of: Character(character.lowercased()))!), shift: character.isUppercase)
    }

    /// Types on the English layout; every space ends a word. Returns the first fix.
    private func type(_ text: String, exceptions: Set<String> = []) -> String? {
        var tracker = LayoutTracker()
        for character in text + " " {
            if character == "<" { tracker.deleteBackward(); continue }
            guard character == " " else { tracker.type(key(character)); continue }
            let fix = tracker.endWord(space: key(" "), layout: english, others: [russian], words: Words(), exceptions: exceptions)
            if let fix { return "\(fix.typed)→\(fix.corrected)" }
        }
        return nil
    }

    @Test(arguments: [
        ("ghbdtn", "ghbdtn→привет"),
        ("Ghbdtn", "Ghbdtn→Привет"),
        ("ghbdtn/", "ghbdtn/→привет."),
        // The keys of ё, not punctuation.
        ("to\\", "to\\→ещё"),
        // Short words wait for one that settles it.
        ("vs gjyzk", "vs gjyzk→мы понял"),
        ("z gjyzk", "z gjyzk→я понял"),
        // A typo: "привт" is in no dictionary.
        ("ghbdn", "ghbdn→привт"),
        ("ghbx<dtn", "ghbdtn→привет"),
    ]) func fixes(typed: String, expected: String) {
        #expect(type(typed) == expected)
    }

    @Test(arguments: ["hello", "Hello,", "vs", "her", "vs hello", "vercel", "x", "hello gjy", ""])
    func leavesAlone(typed: String) {
        #expect(type(typed) == nil)
    }

    @Test func respectsExceptions() {
        #expect(type("ghbdtn", exceptions: ["ghbdtn"]) == nil)
    }

    @Test func worksInTheOtherDirection() {
        var tracker = LayoutTracker()
        "hello".forEach { tracker.type(key($0)) }
        let fix = tracker.endWord(space: nil, layout: russian, others: [english], words: Words(), exceptions: [])
        #expect(fix?.typed == "руддщ" && fix?.corrected == "hello" && fix?.layout == english)
    }

    @Test func guessesEarly() {
        func guess(_ text: String) -> Bool {
            var tracker = LayoutTracker()
            text.forEach { tracker.type(key($0)) }
            return tracker.seemsWrong(layout: english, others: [russian], words: Words(), exceptions: [])
        }
        #expect(guess("ghbd"))
        #expect(!guess("ghb") && !guess("hell") && !guess("verc"))
    }

    @Test func forgetsAfterReset() {
        var tracker = LayoutTracker()
        "ghb".forEach { tracker.type(key($0)) }
        tracker.reset()
        #expect(tracker.word.isEmpty)
    }
}
