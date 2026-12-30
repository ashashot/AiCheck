import Foundation
import NaturalLanguage

/// Corrects Russian text on this Mac: first spelling and punctuation, then grammar.
public actor RussianCorrector {
    private struct Models {
        let spelling: SpellingModel
        let grammar: GrammarModel
    }

    private let folder: URL
    private let idleTime: Duration
    private var models: Models?
    private var unloading: Task<Void, Never>?

    /// The models take about 0.5 GB of memory, so they are released after `idleTime` without use.
    public init(folder: URL, idleTime: Duration = .seconds(300)) {
        self.folder = folder
        self.idleTime = idleTime
    }

    /// Whether the text is mostly Russian. Misspelled Russian is easily taken for a related language,
    /// so only letters that Russian lacks or a confident guess rule it out.
    public static func supports(_ text: String) -> Bool {
        let text = Safeguards.removingLinksAndCode(from: text)
        let letters = text.unicodeScalars.filter(\.properties.isAlphabetic)
        guard !letters.contains(where: { "іїєґўђћџљњјѓќәғқңөұүһ".unicodeScalars.contains($0.properties.lowercaseMapping.unicodeScalars.first!) })
        else { return false }
        guard letters.contains(where: isCyrillic), letters.count(where: isCyrillic) * 2 >= letters.count else { return false }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let (language, confidence) = recognizer.languageHypotheses(withMaximum: 1).first else { return true }
        return language == .russian || confidence < 0.9
    }

    /// Work slang that dictionaries don't have, such as "задеплоил".
    public static func isSlang(_ word: String) -> Bool { Safeguards.isSlang(word) }

    private static func isCyrillic(_ scalar: Unicode.Scalar) -> Bool { (0x0400...0x04FF).contains(scalar.value) }

    public func correct(_ text: String) throws -> String {
        unloading?.cancel()
        defer { scheduleUnloading() }
        let models = try loadedModels()
        return try TextPiece.split(text).map { piece in
            guard piece.content.unicodeScalars.contains(where: Self.isCyrillic) else { return piece.original }
            return try piece.prefix + correct(piece, with: models) + piece.suffix
        }.joined()
    }

    private func correct(_ piece: TextPiece, with models: Models) throws -> String {
        try Task.checkCancellation()
        let sentence = piece.content
        let answer = try models.spelling.correct(sentence)
        let words = TextDiff.words(in: answer)
        let spelling = TextDiff.edits(in: sentence, to: words.map(\.text)) { range in
            let characters = words[range.lowerBound].range.lowerBound..<words[range.upperBound - 1].range.upperBound
            return (answer as NSString).substring(with: NSRange(characters))
        }
        let spelled = Self.apply(spelling, to: sentence, in: piece)
        return Self.apply(try models.grammar.edits(in: spelled), to: spelled, in: piece)
    }

    private static func apply(_ edits: [TextEdit], to sentence: String, in piece: TextPiece) -> String {
        let safeguards = Safeguards(sentence, piece: piece)
        return TextDiff.apply(edits.compactMap(safeguards.check), to: sentence)
    }

    private func loadedModels() throws -> Models {
        if let models { return models }
        let loaded = Models(spelling: try SpellingModel(folder: folder), grammar: try GrammarModel(folder: folder))
        models = loaded
        return loaded
    }

    private func scheduleUnloading() {
        unloading = Task {
            try? await Task.sleep(for: idleTime)
            if !Task.isCancelled { models = nil }
        }
    }
}
