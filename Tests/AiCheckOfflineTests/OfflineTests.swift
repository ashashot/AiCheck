import Foundation
import Testing
@testable import AiCheckOffline

private let models = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Models/ru").standardized

/// Answers of the original Python implementations.
private struct Fixture: Decodable {
    let text: String
    let sage: [Int]
    let words: [String]
    let bert: [Int]
    let grammar: String

    static let all = try! JSONDecoder().decode(
        [Fixture].self, from: Data(contentsOf: Bundle.module.url(forResource: "fixtures", withExtension: "json")!)
    )
}

@Suite struct ReferenceTests {
    @Test func spellingTokensMatch() throws {
        let tokenizer = try SpellingTokenizer(file: models.appending(path: "spelling.json"))
        for fixture in Fixture.all {
            #expect(tokenizer.encode(fixture.text) == fixture.sage, "\(fixture.text)")
            #expect(tokenizer.decode(fixture.sage) == fixture.text)
        }
    }

    @Test func grammarTokensMatch() throws {
        struct File: Decodable { let vocab: [String] }
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: models.appending(path: "grammar.json")))
        let tokenizer = GrammarTokenizer(vocabulary: file.vocab)
        for fixture in Fixture.all {
            #expect(TextDiff.words(in: fixture.text).map(\.text) == fixture.words)
            #expect(tokenizer.encode(fixture.words).ids == fixture.bert, "\(fixture.text)")
        }
    }

    @Test func grammarMatches() throws {
        let grammar = try GrammarModel(folder: models)
        for fixture in Fixture.all {
            #expect(TextDiff.apply(try grammar.edits(in: fixture.text), to: fixture.text) == fixture.grammar)
        }
    }
}

@Suite struct RussianCorrectorTests {
    static let corrector = RussianCorrector(folder: models)

    @Test(arguments: [
        ("Првет, как дила?", "Привет, как дела?"),
        // Everything around the mistakes stays.
        ("  Она хочет учится в универститете \n\n", "  Она хочет учиться в университете. \n\n"),
        ("Спсок:\n- молоко\n- хлеп\n", "Список:\n- молоко\n- хлеб\n"),
        ("Задеплоил фикс на стейджинг", "Задеплоил фикс на стейджинг."),
        ("Команда `git push origin main` неработает", "Команда `git push origin main` не работает."),
        ("Смотри https://example.com/a?b=1&c=2 и пиши на ivan@mail.ru", "Смотри https://example.com/a?b=1&c=2 и пиши на ivan@mail.ru"),
        ("Он сказал: «Я не приду», и ушол.", "Он сказал: «Я не приду», и ушёл."),
        ("Купили за 120 000 ₽ в «М.Видео»", "Купили за 120 000 ₽ в «М.Видео»"),
        ("еще раз спасибо", "Еще раз спасибо!"),
        ("ок", "Ок"),
        ("", ""),
        ("Hello, wrold", "Hello, wrold"),
    ]) func corrects(text: String, expected: String) async throws {
        #expect(try await Self.corrector.correct(text) == expected)
    }

    @Test(arguments: [
        ("Првет, как дила?", true), ("ок", true), ("Проверь PR в GitHub", true), ("Задеплоил фикс", true),
        ("Смотри https://example.com/a/very/long/link?b=1&c=2", true), ("Look https://пример.рф/страница", false),
        ("Hello", false), ("Дякую за вашу допомогу, все чудово", false), ("Привіт", false), ("Сәлем", false), ("123", false),
    ]) func supportsOnlyRussian(text: String, expected: Bool) {
        #expect(RussianCorrector.supports(text) == expected)
    }

    @Test func piecesKeepTheText() {
        let text = "Раз. Два!\r\n\n  1) три:\n" + String(repeating: "слово ", count: 300) + "\n> цитата"
        let pieces = TextPiece.split(text)
        #expect(pieces.map(\.original).joined() == text)
        #expect(pieces.allSatisfy { $0.content.count <= 600 })
    }
}

@Suite struct DumpTests {
    /// Writes what the whole pipeline makes of the texts in a file, for comparing models.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["AICHECK_DUMP"] != nil)) func dump() async throws {
        let path = ProcessInfo.processInfo.environment["AICHECK_DUMP"]!
        let cases = try JSONDecoder().decode([[String]].self, from: Data(contentsOf: URL(filePath: path)))
        let corrector = RussianCorrector(folder: models)
        _ = try await corrector.correct("тест")
        var rows: [[String: Any]] = []
        for item in cases {
            let start = Date()
            let output = RussianCorrector.supports(item[1]) ? try await corrector.correct(item[1]) : item[1]
            rows.append(["l": item[0], "s": item[1], "g": item[2], "o": output, "t": Date().timeIntervalSince(start)])
        }
        try JSONSerialization.data(withJSONObject: rows).write(to: URL(filePath: path + ".out.json"))
    }
}
