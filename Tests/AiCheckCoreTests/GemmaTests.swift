import Foundation
import Testing
@testable import AiCheckCore

@Suite struct GemmaTests {
    @Test func readsAnswer() throws {
        let data = Data(#"{"choices":[{"finish_reason":"stop","message":{"role":"assistant","content":"Привет"}}]}"#.utf8)
        #expect(try GemmaEngine.answer(in: data, status: 200) == "Привет")
    }

    @Test func reportsTextThatDoesNotFit() {
        let cutOff = Data(#"{"choices":[{"finish_reason":"length","message":{"role":"assistant","content":"При"}}]}"#.utf8)
        #expect(throws: CorrectionError.answerCutOff) { try GemmaEngine.answer(in: cutOff, status: 200) }
        let tooLong = Data(#"{"error":{"code":400,"message":"too long","type":"exceed_context_size_error"}}"#.utf8)
        #expect(throws: CorrectionError.answerCutOff) { try GemmaEngine.answer(in: tooLong, status: 400) }
    }

    @Test func asksToDownloadTheModel() async {
        let engine = GemmaEngine(executable: URL(filePath: "/usr/bin/false"), model: URL(filePath: "/nowhere.gguf"))
        await #expect(throws: CorrectionError.gemmaNotDownloaded) { try await engine.complete(system: "", user: "") }
        #expect(CorrectionError.gemmaNotDownloaded.needsSetup)
    }

    @Test func reportsServerThatDoesNotStart() async {
        let engine = GemmaEngine(executable: URL(filePath: "/usr/bin/false"), model: URL(filePath: "/dev/null"))
        await #expect(throws: CorrectionError.self) { try await engine.complete(system: "", user: "") }
    }

    @Test func computesChecksum() async throws {
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try Data("abc".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let checksum = try await GemmaModel.checksum(of: file)
        #expect(checksum == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    /// AICHECK_GEMMA=path/to/model.gguf scripts/test.sh --filter Gemma
    @Test(.enabled(if: ProcessInfo.processInfo.environment["AICHECK_GEMMA"] != nil)) func runsTheRealModel() async throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../..").standardized
        let engine = GemmaEngine(
            executable: root.appending(path: "Vendor/llama/llama-server"),
            model: URL(filePath: ProcessInfo.processInfo.environment["AICHECK_GEMMA"]!)
        )
        for preset in Preset.allCases {
            for text in ["Скинь отчёт до пятницы, а то мы не успеем.", "пришли мне отчот сегодня а то начальник ругаеться", "We will fix this bug tomorow, sorry for the delay."] {
                let start = ContinuousClock.now
                let result = try await Correction(text: text, preset: preset).run(with: engine)
                print("[\(preset)] \(text)\n    → \(result)  (\(ContinuousClock.now - start))")
                #expect((result.first { $0.isLetter }.map { $0 >= "А" } ?? false) == (text.first! >= "А"), "answered in another language")
            }
        }
        await engine.stop()
    }
}
