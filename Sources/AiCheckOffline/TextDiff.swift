import Foundation

/// A word or a single punctuation mark, and where it is in the text (UTF-16 offsets).
struct Word: Equatable {
    let text: String
    let range: Range<Int>
}

/// One change to a text.
struct TextEdit: Equatable {
    var range: Range<Int>
    var replacement: String
}

enum TextDiff {
    static let opening = Set("([{“«\"")
    static let closing = Set(".,;:!?)]}%»”")
    private static let wordPattern = try! NSRegularExpression(pattern: #"\w+(?:'\w+)?|[^\w\s]"#)

    static func words(in text: String) -> [Word] {
        let source = text as NSString
        return wordPattern.matches(in: text, range: NSRange(location: 0, length: source.length)).map {
            Word(text: source.substring(with: $0.range), range: $0.range.location..<NSMaxRange($0.range))
        }
    }

    static func apply(_ edits: [TextEdit], to text: String) -> String {
        let result = NSMutableString(string: text)
        for edit in edits.reversed() {
            result.replaceCharacters(in: NSRange(edit.range), with: edit.replacement)
        }
        return result as String
    }

    /// What has to change in `text` to turn its words into `corrected`. Everything else, such as the author's
    /// spacing, stays. `render` spells out a stretch of the corrected words.
    static func edits(in text: String, to corrected: [String], render: (Range<Int>) -> String) -> [TextEdit] {
        let source = text as NSString
        let words = words(in: text)
        func character(_ index: Int) -> Character? {
            source.substring(with: source.rangeOfComposedCharacterSequence(at: index)).first
        }
        func isWordCharacter(_ character: Character?) -> Bool { character?.isLetter == true || character?.isNumber == true }

        return changes(from: words.map(\.text), to: corrected).map { old, new in
            var replacement = new.isEmpty ? "" : render(new)
            if old.isEmpty {
                guard old.lowerBound < words.count else {
                    let end = words.last?.range.upperBound ?? 0
                    return TextEdit(range: end..<end, replacement: (isWordCharacter(replacement.first) ? " " : "") + replacement)
                }
                let next = words[old.lowerBound]
                if replacement == "-", old.lowerBound > 0,
                   isWordCharacter(words[old.lowerBound - 1].text.last), isWordCharacter(next.text.first) {
                    // что то → что-то
                    return TextEdit(range: words[old.lowerBound - 1].range.upperBound..<next.range.lowerBound, replacement: "-")
                }
                var start = next.range.lowerBound
                if let last = replacement.last, opening.contains(last) {
                    // An opening mark hugs the next word.
                } else if old.lowerBound == 0 || isWordCharacter(next.text.first) {
                    replacement += " "
                } else {
                    replacement = " " + replacement
                }
                if let first = replacement.first, closing.contains(first), start > 0, character(start - 1) == " " {
                    start -= 1
                }
                return TextEdit(range: start..<next.range.lowerBound, replacement: replacement)
            }

            var start = words[old.lowerBound].range.lowerBound, end = words[old.upperBound - 1].range.upperBound
            if replacement.isEmpty {
                let before = start > 0 ? character(start - 1) : nil
                if end < source.length, character(end) == " ",
                   before == nil || before!.isWhitespace || opening.contains(before!) {
                    end += 1
                } else if before == " " {
                    start -= 1
                }
            } else if closing.contains(replacement.first!), start > 0, character(start - 1) == " " {
                start -= 1
            }
            return TextEdit(range: start..<end, replacement: replacement)
        }
    }

    /// The stretches that differ, as ranges in `old` and `new`. Finds the longest common stretch, then
    /// repeats on both sides of it, which keeps phrases together better than a shortest edit script.
    static func changes(from old: [String], to new: [String]) -> [(old: Range<Int>, new: Range<Int>)] {
        var positions: [String: [Int]] = [:]
        for (index, word) in new.enumerated() { positions[word, default: []].append(index) }
        var matches: [(old: Int, new: Int, count: Int)] = []

        func match(_ a: Range<Int>, _ b: Range<Int>) {
            var best = (old: a.lowerBound, new: b.lowerBound, count: 0)
            var lengths: [Int: Int] = [:]
            for i in a {
                var next: [Int: Int] = [:]
                for j in positions[old[i]] ?? [] where b.contains(j) {
                    let count = (lengths[j - 1] ?? 0) + 1
                    next[j] = count
                    if count > best.count { best = (i - count + 1, j - count + 1, count) }
                }
                lengths = next
            }
            guard best.count > 0 else { return }
            match(a.lowerBound..<best.old, b.lowerBound..<best.new)
            matches.append(best)
            match(best.old + best.count..<a.upperBound, best.new + best.count..<b.upperBound)
        }
        match(old.indices, new.indices)

        var result: [(old: Range<Int>, new: Range<Int>)] = []
        var i = 0, j = 0
        for match in matches + [(old.count, new.count, 0)] {
            if i < match.old || j < match.new { result.append((i..<match.old, j..<match.new)) }
            i = match.old + match.count
            j = match.new + match.count
        }
        return result
    }
}
