import Foundation

/// SAGE: rewrites a Russian sentence without spelling mistakes and with punctuation.
final class SpellingModel {
    private let encoder: OnnxModel
    private let decoder: OnnxModel
    private let tokenizer: SpellingTokenizer

    init(folder: URL) throws {
        encoder = try OnnxModel(folder.appending(path: "spelling-encoder.onnx"))
        decoder = try OnnxModel(folder.appending(path: "spelling-decoder.onnx"))
        tokenizer = try SpellingTokenizer(file: folder.appending(path: "spelling.json"))
    }

    func correct(_ sentence: String) throws -> String {
        let ids = tokenizer.encode(sentence)
        let mask = try Tensor(ids.map { _ in 1 })
        let hidden = try encoder.run(["input_ids": Tensor(ids), "attention_mask": mask], outputs: ["hidden"])[0]
        var answer = [tokenizer.start]
        for _ in 0..<ids.count * 3 / 2 + 10 {
            try Task.checkCancellation()
            let scores = try decoder.run(
                ["ids": Tensor(answer), "hidden": hidden, "attention_mask": mask], outputs: ["logits"]
            )[0]
            let next = try scores.argmax()
            if next == tokenizer.end {
                return tokenizer.decode(answer.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            answer.append(next)
        }
        // It didn't come to an end, so it was repeating itself.
        return sentence
    }
}

/// GPT-2 style byte-level BPE.
final class SpellingTokenizer {
    private struct File: Decodable {
        let tokens: [String]
        let merges: [String]
        let special: [Int]
        let prefix: [Int]
        let start: Int
        let end: Int
    }

    private static let pattern = try! NSRegularExpression(
        pattern: #"'s|'t|'re|'ve|'m|'ll|'d| ?\p{L}+| ?\p{N}+| ?[^\s\p{L}\p{N}]+|\s+(?!\S)|\s+"#
    )
    /// Every byte has a printable stand-in, so that tokens are readable strings.
    private static let characters: [Character] = {
        let printable = Set(33...126).union(161...172).union(174...255)
        var extra = 256
        return (0...255).map { byte in
            if printable.contains(byte) { return Character(Unicode.Scalar(UInt8(byte))) }
            defer { extra += 1 }
            return Character(Unicode.Scalar(extra)!)
        }
    }()
    private static let bytes = Dictionary(uniqueKeysWithValues: zip(characters, UInt8.min...UInt8.max))

    private let file: File
    private let ids: [String: Int]
    private let ranks: [String: Int]
    private let special: Set<Int>
    var start: Int { file.start }
    var end: Int { file.end }

    init(file url: URL) throws {
        file = try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
        ids = Dictionary(file.tokens.enumerated().map { ($1, $0) }) { first, _ in first }
        ranks = Dictionary(file.merges.enumerated().map { ($1, $0) }) { first, _ in first }
        special = Set(file.special)
    }

    func encode(_ text: String) -> [Int] {
        let source = text as NSString
        let pieces = Self.pattern.matches(in: text, range: NSRange(location: 0, length: source.length))
        return file.prefix + pieces.flatMap { merge(source.substring(with: $0.range)) }.compactMap { ids[$0] }
    }

    func decode(_ tokens: some Sequence<Int>) -> String {
        let bytes = tokens.lazy.filter { !self.special.contains($0) }
            .flatMap { self.file.tokens[$0] }.compactMap { Self.bytes[$0] }
        return String(decoding: Array(bytes), as: UTF8.self)
    }

    private func merge(_ piece: String) -> [String] {
        var parts = piece.utf8.map { String(Self.characters[Int($0)]) }
        while parts.count > 1 {
            let best = parts.indices.dropLast()
                .compactMap { index in ranks["\(parts[index]) \(parts[index + 1])"].map { (rank: $0, index: index) } }
                .min { ($0.rank, $0.index) < ($1.rank, $1.index) }
            guard let best else { break }
            parts.replaceSubrange(best.index...best.index + 1, with: [parts[best.index] + parts[best.index + 1]])
        }
        return parts
    }
}
