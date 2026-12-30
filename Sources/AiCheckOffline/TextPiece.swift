import Foundation
import NaturalLanguage

/// A few sentences the models can take at once, with everything around them that must stay as it is.
struct TextPiece: Equatable {
    /// Indentation and a list marker.
    var prefix = ""
    var content: String
    /// Spaces, line breaks, and a closing ":" or ";" that the models would turn into a full stop.
    var suffix = ""
    var isListItem = false

    var original: String { prefix + content + suffix }

    private static let marker = try! NSRegularExpression(pattern: #"^\s*(?:(?:[-*•–—]|\d+[.)]|#{1,6}|>)\s+(?:\[[ xX]\]\s+)?)?"#)
    private static let comfortableLength = 300
    private static let maximumLength = 600

    static func split(_ text: String) -> [TextPiece] {
        var pieces: [TextPiece] = [], line = ""
        for character in text {
            line.append(character)
            if character.isNewline {
                pieces += split(line: line)
                line = ""
            }
        }
        return pieces + split(line: line)
    }

    private static func split(line: String) -> [TextPiece] {
        guard !line.isEmpty else { return [] }
        let source = line as NSString
        let prefix = source.substring(with: marker.firstMatch(in: line, range: NSRange(location: 0, length: source.length))!.range)
        let isListItem = prefix.contains { !$0.isWhitespace }
        var pieces = sentences(in: source.substring(from: (prefix as NSString).length)).map { sentence in
            let end = sentence.lastIndex { !$0.isWhitespace && $0 != ":" && $0 != ";" }.map(sentence.index(after:))
                ?? sentence.startIndex
            return TextPiece(content: String(sentence[..<end]), suffix: String(sentence[end...]), isListItem: isListItem)
        }
        if pieces.isEmpty { pieces = [TextPiece(content: "")] }
        pieces[0].prefix = prefix
        return pieces
    }

    /// Whole sentences, as many as fit: the more context, the better the punctuation.
    private static func sentences(in text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        var result: [String] = []
        for range in tokenizer.tokens(for: text.startIndex..<text.endIndex) {
            for part in pieces(of: text[range]) {
                if let last = result.last, last.count + part.count <= comfortableLength {
                    result[result.count - 1] += part
                } else {
                    result.append(part)
                }
            }
        }
        return result
    }

    private static func pieces(of sentence: Substring) -> [String] {
        var rest = sentence, result: [String] = []
        while rest.count > maximumLength {
            let limit = rest.index(rest.startIndex, offsetBy: comfortableLength)
            let end = rest[..<limit].lastIndex(where: \.isWhitespace).map(rest.index(after:)) ?? limit
            result.append(String(rest[..<end]))
            rest = rest[end...]
        }
        return result + [String(rest)]
    }
}
