import Foundation

/// Keeps small models away from what they tend to break: links, code, Latin words, numbers, quotes, symbols
/// and work slang.
struct Safeguards {
    private static let linksAndCode = #"`[^`\n]+`|(?:https?://|www\.)\S+|\S+@\S+|@\w+"#
    private static let links = try! NSRegularExpression(pattern: linksAndCode)
    private static let untouchable = try! NSRegularExpression(
        pattern: linksAndCode + #"|\S*[A-Za-z0-9]\S*|[^\p{L}\p{N}\s.,;:!?…–—-]"#
    )
    /// Words the spelling model doesn't know and replaces with similar ones: "задеплоил" became "заделил".
    /// Found by running it on a list of common slang; see docs/decisions.md.
    private static let slang: NSRegularExpression = {
        let verbPrefix = "(?:за|от|с|рас|раз|по|пере|вы|про|на|до|при|у)?"
        let verbs = "депло|коммит|мерж|мёрж|мердж|апрув|апдейт|хардкод|билд|дебаж|рефактор|релиз|гугл|юза|логин|фикс|шар(?:ил|ить|ю|ь)|пуш(?:и|у|ь|ну|\\b)|пар(?:сил|сить|сер|синг)"
        let nouns = "коммент|пул-?реквест|ревью|хотфикс|фич|баг|таск(?:а|у|и|е|ов|ам|ой|ах)?\\b|тикет|спринт|дейлик|созвон|бэклог|беклог|бэкенд|бекенд|фронтенд|фронт|стейдж|прод(?:а|е|у|акшн)?\\b|слак|джир|фигм|ноушен|гитхаб|гитлаб|докер|кубер|эндпоинт|апишк|апи\\b|токен|кэш|легаси|скоуп|фидбек|фидбэк|онбординг|лендинг|лид(?:ы|ов|а)?\\b|промпт|нейросет|скрин|аккаунт|юзер|фриланс|кейс|питч|инвойс|оффер|плагин|фреймворк|хостинг"
        return try! NSRegularExpression(pattern: "\\b\(verbPrefix)(?:\(verbs))\\w*|\\b(?:\(nouns))\\w*", options: .caseInsensitive)
    }()

    private let source: NSString
    private let protected: [Range<Int>]
    private let linkEnds: Set<Int>
    private let piece: TextPiece

    /// `sentence` is the content of `piece`, possibly already corrected in part.
    init(_ sentence: String, piece: TextPiece) {
        source = sentence as NSString
        self.piece = piece
        let all = NSRange(location: 0, length: source.length)
        linkEnds = Set(Self.links.matches(in: sentence, range: all).map { NSMaxRange($0.range) })
        protected = [Self.untouchable, Self.slang].flatMap { pattern in
            pattern.matches(in: sentence, range: all).map { Range($0.range)! }
        }
    }

    static func isSlang(_ word: String) -> Bool {
        let all = NSRange(location: 0, length: word.utf16.count)
        return slang.firstMatch(in: word, range: all)?.range == all
    }

    /// The text without the parts that say nothing about its language.
    static func removingLinksAndCode(from text: String) -> String {
        text.replacingOccurrences(of: linksAndCode, with: " ", options: .regularExpression)
    }

    /// The harmless part of an edit, or nil if nothing is left of it.
    func check(_ edit: TextEdit) -> TextEdit? {
        var edit = edit
        let original = source.substring(with: NSRange(edit.range))
        if edit.range.upperBound == source.length, keepsEnding,
           original.last.map(Self.isStop) != true {
            while let last = edit.replacement.last, Self.isStop(last) { edit.replacement.removeLast() }
        }
        if piece.isListItem, edit.range.lowerBound == 0, original.first?.isLowercase == true {
            edit.replacement = edit.replacement.prefix(1).lowercased() + edit.replacement.dropFirst()
        }
        edit.replacement = Self.keepingYo(of: original, in: edit.replacement)
        guard original != edit.replacement, edit.replacement.allSatisfy(Self.isExpected) else { return nil }

        // Punctuation right after a link becomes part of it in many apps.
        if edit.range.isEmpty, linkEnds.contains(edit.range.lowerBound) { return nil }
        let touchesProtected = protected.contains { range in
            // A comma next to a protected word is fine, inside it is not.
            edit.range.isEmpty
                ? range.lowerBound < edit.range.lowerBound && edit.range.lowerBound < range.upperBound
                : range.overlaps(edit.range)
        }
        return touchesProtected ? nil : edit
    }

    /// List items, single words and lines before a colon have no full stop on purpose.
    private var keepsEnding: Bool {
        piece.isListItem || piece.suffix.first.map(":;".contains) == true || !piece.content.contains(where: \.isWhitespace)
    }

    /// The models answer with garbage such as "$$^^" for characters they don't know.
    private static func isExpected(_ character: Character) -> Bool {
        character.isWhitespace || ".,;:!?…–—-".contains(character)
            || character.unicodeScalars.allSatisfy { (0x0400...0x04FF).contains($0.value) }
    }

    private static func isStop(_ character: Character) -> Bool { ".…!?,".contains(character) }

    /// "еще" and "ещё" are both correct; that choice is the author's.
    private static func keepingYo(of original: String, in replacement: String) -> String {
        func folded(_ text: String) -> String { text.lowercased().replacing("ё", with: "е") }
        guard folded(original) == folded(replacement), original.count == replacement.count else { return replacement }
        return String(zip(original, replacement).map { old, new in
            Character(new.isUppercase ? old.uppercased() : old.lowercased())
        })
    }
}
