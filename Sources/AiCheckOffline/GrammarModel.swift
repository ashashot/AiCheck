import Foundation

/// Proofbird GECToR: gives every word an edit, such as "add a comma" or "change the ending", and repeats
/// until nothing changes. A port of the reference `quickstart.py` published with the model (Apache-2.0).
final class GrammarModel {
    private struct File: Decodable {
        let vocab: [String]
        let labels: [String]
        let incorrect: Int
        let minErrorProbability: Float
    }

    private static let keep = "$KEEP"
    private static let start = "$START"
    private let model: OnnxModel
    private let file: File
    private let verbs: [String: String]
    private let tokenizer: GrammarTokenizer

    init(folder: URL) throws {
        model = try OnnxModel(folder.appending(path: "grammar.onnx"))
        file = try JSONDecoder().decode(File.self, from: Data(contentsOf: folder.appending(path: "grammar.json")))
        verbs = try JSONDecoder().decode(
            [String: String].self, from: Data(contentsOf: folder.appending(path: "grammar-verbs.json"))
        )
        tokenizer = GrammarTokenizer(vocabulary: file.vocab)
    }

    func edits(in sentence: String) throws -> [TextEdit] {
        let trimmed = String(sentence.reversed().drop { $0.isWhitespace }.reversed())
        guard let last = trimmed.last else { return [] }
        // The model expects a full stop, so it gets one that the text doesn't.
        let addsStop = last.isLetter || last.isNumber
        let text = (addsStop ? trimmed + "." : trimmed).replacing("’", with: "'")

        var words = TextDiff.words(in: text).map(\.text)
        for _ in 0..<5 {
            try Task.checkCancellation()
            let edited = zip([Self.start] + words, try labels(for: words)).map(edit)
            let joined = edited.filter { !$0.isEmpty }.joined(separator: " ")
                .replacing(" $MERGE_HYPHEN ", with: "-").replacing(" $MERGE_SPACE ", with: "")
            let new = joined.split(whereSeparator: \.isWhitespace).filter { $0 != Self.start }
                .flatMap { TextDiff.words(in: String($0)).map(\.text) }
            if new == words { break }
            words = new
        }
        let end = trimmed.utf16.count
        return TextDiff.edits(in: text, to: words) { Self.join(words[$0]) }
            .filter { !addsStop || $0.range.upperBound <= end }
    }

    /// One label for the start of the sentence and one for each word.
    private func labels(for words: [String]) throws -> [String] {
        let (ids, wordIndices) = tokenizer.encode(words)
        let outputs = try model.run(
            ["input_ids": Tensor(ids), "attention_mask": Tensor(ids.map { _ in 1 })], outputs: ["logits_labels", "logits_d"]
        )
        let scores = try outputs[0].rows(of: file.labels.count), errors = try outputs[1].rows(of: 2)

        var predicted = [String](repeating: Self.keep, count: words.count + 1), chosen = predicted
        var seen = Set<Int>(), highestError: Float = 0
        for (token, word) in wordIndices.enumerated() {
            // The label of a word is read at its first token.
            guard let word, seen.insert(word).inserted else { continue }
            let probabilities = Self.softmax(scores[token])
            let best = probabilities.indices.max { probabilities[$0] < probabilities[$1] }!
            predicted[word] = file.labels[best]
            if probabilities[best] >= file.minErrorProbability { chosen[word] = file.labels[best] }
            highestError = max(highestError, Self.softmax(errors[token])[file.incorrect])
        }
        guard highestError >= file.minErrorProbability else { return predicted.map { _ in Self.keep } }

        // Joining two words can take two edits: do both or neither.
        for index in predicted.indices.dropLast()
        where predicted[index] == "$MERGE_SPACE" && predicted[index + 1] == "$TRANSFORM_CASE_LOWER"
            && (chosen[index] == "$MERGE_SPACE") != (chosen[index + 1] == "$TRANSFORM_CASE_LOWER") {
            chosen[index] = Self.keep
            chosen[index + 1] = Self.keep
        }
        return chosen
    }

    private func edit(_ word: String, _ label: String) -> String {
        func argument(_ prefix: String) -> String? { label.hasPrefix(prefix) ? String(label.dropFirst(prefix.count)) : nil }

        if let addition = argument("$APPEND_") { return "\(word) \(addition)" }
        if word == Self.start || label == Self.keep { return word }
        if let replacement = argument("$REPLACE_") { return replacement }
        if label == "$DELETE" { return "" }
        if label.hasPrefix("$MERGE_") { return "\(word) \(label)" }
        if let suffixes = argument("$TRANSFORM_SUF_")?.split(separator: "_", maxSplits: 1, omittingEmptySubsequences: false),
           suffixes.count == 2, word.hasSuffix(suffixes[0]) {
            return String(word.dropLast(suffixes[0].count) + suffixes[1])
        }
        if let swap = argument("$TRANSFORM_SWAP_") { return Self.swap(word, swap) }
        if let form = argument("$TRANSFORM_VERB_") { return verbs["\(word)_\(form)"] ?? word }
        switch label {
        case "$TRANSFORM_CASE_CAPITAL": return word.prefix(1).uppercased() + word.dropFirst().lowercased()
        case "$TRANSFORM_CASE_LOWER": return word.lowercased()
        case "$TRANSFORM_CASE_UPPER": return word.uppercased()
        default: return word
        }
    }

    /// "1_ться_тся" replaces the first "ться" in the word with "тся".
    static func swap(_ word: String, _ rule: String) -> String {
        let parts = rule.split(separator: "_", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, let occurrence = Int(parts[0]), occurrence > 0, !parts[1].isEmpty else { return word }
        var searchStart = word.startIndex, found: Range<String.Index>?
        for _ in 0..<occurrence {
            found = word.range(of: parts[1], options: .caseInsensitive, range: searchStart..<word.endIndex)
            guard let found else { return word }
            searchStart = word.index(after: found.lowerBound)
        }
        let isCapital = word[found!.lowerBound].isUppercase
        return word.replacingCharacters(in: found!, with: isCapital ? parts[2].prefix(1).uppercased() + parts[2].dropFirst() : parts[2])
    }

    /// Words back to normal text: no space before a closing mark or after an opening one.
    static func join(_ words: some Sequence<String>) -> String {
        words.reduce(into: "") { text, word in
            let hugsPrevious = word.first.map(TextDiff.closing.contains) ?? true
            let hugsNext = text.last.map { $0 != "\"" && TextDiff.opening.contains($0) } ?? true
            if !hugsPrevious && !hugsNext { text += " " }
            text += word
        }
    }

    private static func softmax(_ values: [Float]) -> [Float] {
        let highest = values.max() ?? 0
        let powers = values.map { exp($0 - highest) }
        let sum = powers.reduce(0, +)
        return powers.map { $0 / sum }
    }
}

/// BERT WordPiece for text that is already split into words.
struct GrammarTokenizer {
    private let ids: [String: Int]

    init(vocabulary: [String]) {
        ids = Dictionary(vocabulary.enumerated().map { ($1, $0) }) { first, _ in first }
    }

    /// The tokens and, for each, its word counted from 1. The first token stands for the start of the sentence.
    func encode(_ words: [String]) -> (ids: [Int], words: [Int?]) {
        var result = [ids["[CLS]"]!], indices: [Int?] = [0]
        for (index, word) in words.enumerated() {
            for part in Self.split(word) {
                let pieces = pieces(of: part)
                result += pieces
                indices += pieces.map { _ in index + 1 }
            }
        }
        return (result + [ids["[SEP]"]!], indices + [nil])
    }

    /// Apostrophes and underscores inside a word are tokens of their own; invisible characters are dropped.
    private static func split(_ word: String) -> [String] {
        var parts = [""]
        for scalar in word.precomposedStringWithCanonicalMapping.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .control, .format: continue
            case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
                 .initialPunctuation, .finalPunctuation, .otherPunctuation:
                parts += [String(scalar), ""]
            default: parts[parts.count - 1].unicodeScalars.append(scalar)
            }
        }
        return parts.filter { !$0.isEmpty }
    }

    private func pieces(of word: String) -> [Int] {
        let characters = Array(word.unicodeScalars)
        let unknown = [ids["[UNK]"]!]
        guard characters.count <= 100 else { return unknown }
        var result: [Int] = [], start = 0
        while start < characters.count {
            var end = characters.count, found: Int?
            while end > start {
                var piece = start == 0 ? "" : "##"
                piece.unicodeScalars.append(contentsOf: characters[start..<end])
                found = ids[piece]
                if found != nil { break }
                end -= 1
            }
            guard let found else { return unknown }
            result.append(found)
            start = end
        }
        return result
    }
}
