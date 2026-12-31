import Foundation
import Testing
@testable import AiCheckCore

struct OllamaEngineTests {
    @Test func listsOnlyTextModels() throws {
        let json = """
        {"models":[{"name":"qwen:4b","size":4,"capabilities":["completion"]},
                   {"name":"bge-m3","size":1,"capabilities":["embedding"]},
                   {"name":"old","size":2}]}
        """
        #expect(try OllamaEngine.textModels(in: Data(json.utf8)) == [OllamaModel(name: "old", size: 2), OllamaModel(name: "qwen:4b", size: 4)])
    }

    @Test func reportsCutOffAnswer() {
        let json = #"{"message":{"role":"assistant","content":"Hel"},"done_reason":"length"}"#
        #expect(throws: CorrectionError.answerCutOff) { try OllamaEngine.answer(in: Data(json.utf8)) }
    }
}

struct ClaudeEngineTests {
    private func answer(_ json: String, stderr: String = "") throws -> String {
        try ClaudeEngine.answer(in: ProcessOutput(status: 0, stdout: Data(json.utf8), stderr: Data(stderr.utf8)))
    }

    @Test func readsAnswer() throws {
        #expect(try answer(#"{"result":"Hello","is_error":false,"stop_reason":"end_turn"}"#) == "Hello")
    }

    @Test func mapsErrors() {
        #expect(throws: CorrectionError.claudeSignedOut) {
            try answer(#"{"result":"Not logged in · Please run /login","is_error":true}"#)
        }
        #expect(throws: CorrectionError.engine("Claude: Limit reached")) {
            try answer(#"{"result":"Limit reached","is_error":true}"#)
        }
        #expect(throws: CorrectionError.engine("Claude: boom")) { try answer("", stderr: "boom\n") }
    }

    @Test func readsAccount() {
        #expect(ClaudeAccount.parse(Data(#"{"loggedIn":false}"#.utf8)) == .signedOut)
        #expect(ClaudeAccount.parse(Data(#"{"loggedIn":true,"email":"a@b.c","subscriptionType":"pro"}"#.utf8))
            == .signedIn(email: "a@b.c", plan: "pro"))
        #expect(ClaudeAccount.parse(Data(#"{"loggedIn":true,"authMethod":"api_key"}"#.utf8)) == .signedIn(email: nil, plan: nil))
    }

    /// Anthropic's terms: an app that runs Claude Code must not restrict how the user signs in.
    @Test func environmentKeepsTheUsersSignIn() {
        let result = ClaudeCLI.environment(
            from: ["ANTHROPIC_API_KEY": "k", "CLAUDECODE": "1", "CLAUDE_CONFIG_DIR": "/c", "HOME": "/h"],
            executable: URL(filePath: "/x/bin/claude")
        )
        #expect(result["ANTHROPIC_API_KEY"] == "k" && result["CLAUDECODE"] == nil)
        #expect(result["CLAUDE_CONFIG_DIR"] == "/c" && result["HOME"] == "/h")
        #expect(result["PATH"]?.hasPrefix("/x/bin:") == true)
    }
}

struct CodexEngineTests {
    private func answer(_ lines: String..., stderr: String = "") throws -> String {
        try CodexEngine.answer(in: ProcessOutput(
            status: 0, stdout: Data(lines.joined(separator: "\n").utf8), stderr: Data(stderr.utf8)
        ))
    }

    @Test func readsAnswerPastWarnings() throws {
        #expect(try answer(
            #"{"type":"thread.started","thread_id":"1"}"#,
            #"{"type":"item.completed","item":{"type":"error","message":"Code Mode is unavailable"}}"#,
            #"{"type":"item.completed","item":{"type":"agent_message","text":"Привет"}}"#,
            #"{"type":"turn.completed","usage":{"input_tokens":1}}"#
        ) == "Привет")
    }

    @Test func mapsErrors() {
        #expect(throws: CorrectionError.engine("Codex: Limit reached")) {
            try answer(#"{"type":"error","message":"x"}"#, #"{"type":"turn.failed","error":{"message":"Limit reached"}}"#)
        }
        #expect(throws: CorrectionError.codexSignedOut) { try answer(stderr: "Error: Not logged in. Run `codex login`") }
        #expect(throws: CorrectionError.engine("Codex: boom")) { try answer(stderr: "boom\n") }
    }

    @Test func turnsOffOnlyKnownFeatures() {
        let list = """
        apps          stable             true
        shell_tool    stable             true
        code_mode     under development  false
        browser_use   removed            true
        """
        #expect(CodexEngine.features(in: list) == ["apps", "shell_tool"])
    }

    @Test func runsWithoutToolsOrHistory() {
        let arguments = CodexEngine.arguments(model: "m", instructions: URL(filePath: "/a b/\"c.md"), features: ["shell_tool"])
        #expect(arguments.contains("--ephemeral") && arguments.contains("--ignore-user-config"))
        #expect(arguments.contains("features.shell_tool=false") && arguments.contains("read-only"))
        #expect(arguments.contains(#"model_instructions_file="/a b/\"c.md""#))
        #expect(!CodexEngine.arguments(model: "", instructions: URL(filePath: "/a"), features: []).contains("--model"))
    }

    @Test func readsAccountAndModels() {
        #expect(CodexAccount.parse("Logged in using ChatGPT", status: 0) == .chatGPT)
        #expect(CodexAccount.parse("Logged in using an API key - sk-***", status: 0) == .apiKey)
        #expect(CodexAccount.parse("Not logged in", status: 1) == .signedOut)
        let json = #"{"models":[{"slug":"a","display_name":"A","visibility":"list"},{"slug":"b","visibility":"hide"}]}"#
        #expect(CodexEngine.models(in: Data(json.utf8)) == [CodexModel(id: "a", title: "A")])
    }

    @Test func environmentNeverCarriesApiKeys() {
        let result = CodexCLI.environment(
            from: ["OPENAI_API_KEY": "k", "CODEX_API_KEY": "k", "CODEX_HOME": "/c"], executable: URL(filePath: "/x/bin/codex")
        )
        #expect(result["OPENAI_API_KEY"] == nil && result["CODEX_API_KEY"] == nil && result["CODEX_HOME"] == "/c")
        #expect(result["PATH"]?.hasPrefix("/x/bin:") == true)
    }
}

struct ProcessRunnerTests {
    @Test func passesLargeInputThrough() async throws {
        let input = Data(repeating: 97, count: 1_000_000)
        let output = try await runProcess(URL(filePath: "/bin/cat"), [], input: input, timeout: .seconds(20))
        #expect(output.stdout == input && output.status == 0)
    }

    @Test func survivesProcessThatIgnoresInput() async throws {
        let input = Data(repeating: 97, count: 1_000_000)
        let output = try await runProcess(URL(filePath: "/usr/bin/false"), [], input: input, timeout: .seconds(20))
        #expect(output.status == 1)
    }

    @Test func timesOut() async {
        await #expect(throws: CorrectionError.timedOut) {
            try await runProcess(URL(filePath: "/bin/sleep"), ["20"], timeout: .milliseconds(200))
        }
    }

    @Test func cancellationStopsTheProcess() async {
        let clock = ContinuousClock(), start = clock.now
        let task = Task { try await runProcess(URL(filePath: "/bin/sleep"), ["20"], timeout: .seconds(30)) }
        try? await Task.sleep(for: .milliseconds(200))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(clock.now - start < .seconds(5))
    }
}
