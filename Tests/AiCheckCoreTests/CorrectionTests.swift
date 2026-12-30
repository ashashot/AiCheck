import Foundation
import Testing
@testable import AiCheckCore

private struct StubEngine: CorrectionEngine {
    let answer: String
    func complete(system: String, user: String) async throws -> String { answer }
}

struct CorrectionTests {
    @Test(arguments: [
        ("helo", "Hello", "Hello"),
        ("  helo\n\n", "Hello\n", "  Hello\n\n"),
        ("helo", "<text>\nHello\n</text>", "Hello"),
        ("helo", "<think>hmm</think>\n\nHello", "Hello"),
        ("a\nb", "A\nB", "A\nB"),
        ("<text>x</text>", "<text>X</text>", "<text>X</text>"),
    ])
    func cleansAnswerAndKeepsSurroundingWhitespace(text: String, answer: String, expected: String) async throws {
        #expect(try await Correction(text: text, preset: .fix).run(with: StubEngine(answer: answer)) == expected)
    }

    @Test(arguments: ["", " \n", "<text></text>"])
    func rejectsEmptyAnswer(answer: String) async {
        await #expect(throws: CorrectionError.emptyAnswer) {
            try await Correction(text: "helo", preset: .fix).run(with: StubEngine(answer: answer))
        }
    }

    @Test func regeneratingShowsTheRejectedVersion() {
        #expect(!Correction(text: "a", preset: .fix).userMessage.contains("<rejected>"))
        #expect(Correction(text: "a", preset: .fix, rejected: "B").userMessage.contains("<rejected>\nB\n</rejected>"))
    }

    @Test func namesTheLanguageWhenItIsClear() {
        #expect(Correction(text: "Скинь отчёт до пятницы, а то мы не успеем.", preset: .friendly).languageRule.contains("Russian"))
        #expect(Correction(text: "We will fix this bug tomorrow.", preset: .friendly).languageRule.contains("English"))
        #expect(Correction(text: "123", preset: .friendly).languageRule == "Write in the language of the text.")
    }

    @Test func presetsGiveDifferentPrompts() {
        #expect(Set(Preset.allCases.map { Correction(text: "a", preset: $0).systemPrompt }).count == 3)
    }
}
