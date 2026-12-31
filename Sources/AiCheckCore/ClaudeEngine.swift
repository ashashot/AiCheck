import Foundation

/// Runs the user's own Claude Code, signed in the way they chose: with a Claude subscription or for API billing.
/// AiCheck never sees or stores the credentials.
public struct ClaudeEngine: CorrectionEngine {
    public enum Model: String, CaseIterable, Identifiable, Sendable {
        case haiku, sonnet, opus

        public var id: Self { self }

        public var title: String {
            switch self {
            case .haiku: "Haiku (fastest)"
            case .sonnet: "Sonnet (balanced)"
            case .opus: "Opus (most capable)"
            }
        }
    }

    let model: Model

    public init(model: Model) {
        self.model = model
    }

    public func complete(system: String, user: String) async throws -> String {
        // The text goes through stdin, so it never shows up in the process list.
        let output = try await ClaudeCLI.run(
            Self.arguments(model: model, system: system),
            input: Data(user.utf8),
            timeout: .seconds(120)
        )
        return try Self.answer(in: output)
    }

    /// A bare completion: no tools, no user settings, hooks or MCP servers, nothing saved to history.
    static func arguments(model: Model, system: String) -> [String] {
        [
            "-p", "--model", model.rawValue, "--effort", "low",
            "--system-prompt", system,
            "--tools", "", "--safe-mode", "--strict-mcp-config", "--setting-sources", "",
            "--disable-slash-commands", "--no-session-persistence",
            "--output-format", "json",
        ]
    }

    static func answer(in output: ProcessOutput) throws -> String {
        guard let response = try? JSONDecoder().decode(Response.self, from: output.stdout) else {
            let details = String(decoding: output.stderr, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw CorrectionError.engine("Claude: \(details.isEmpty ? "unexpected response" : details)")
        }
        if response.isError {
            let message = response.result ?? "unknown error"
            throw message.contains("/login") ? CorrectionError.claudeSignedOut : .engine("Claude: \(message)")
        }
        if response.stopReason == "max_tokens" { throw CorrectionError.answerCutOff }
        return response.result ?? ""
    }

    private struct Response: Decodable {
        let result: String?
        let isError: Bool
        let stopReason: String?

        enum CodingKeys: String, CodingKey {
            case result
            case isError = "is_error"
            case stopReason = "stop_reason"
        }
    }
}

/// The Claude account Claude Code is signed in to.
public enum ClaudeAccount: Equatable, Sendable {
    case notInstalled
    case signedOut
    /// No plan means that the API bills every request.
    case signedIn(email: String?, plan: String?)

    public static func current() async -> ClaudeAccount {
        do {
            // Exits with 1 when signed out, but still prints the status.
            let output = try await ClaudeCLI.run(["auth", "status", "--json"], timeout: .seconds(20))
            return parse(output.stdout)
        } catch CorrectionError.claudeNotInstalled {
            return .notInstalled
        } catch {
            return .signedOut
        }
    }

    /// Opens Anthropic's sign-in page in the browser and returns once the user has finished there.
    public static func signIn(forAPIBilling: Bool = false) async throws {
        let output = try await ClaudeCLI.run(
            ["auth", "login", forAPIBilling ? "--console" : "--claudeai"], timeout: .seconds(300)
        )
        guard output.status == 0 else {
            throw CorrectionError.engine("Sign-in didn't finish. Try again.")
        }
    }

    static func parse(_ data: Data) -> ClaudeAccount {
        struct Status: Decodable {
            let loggedIn: Bool
            let email: String?
            let subscriptionType: String?
        }
        guard let status = try? JSONDecoder().decode(Status.self, from: data), status.loggedIn else {
            return .signedOut
        }
        return .signedIn(email: status.email, plan: status.subscriptionType)
    }
}

enum ClaudeCLI {
    static func run(_ arguments: [String], input: Data = Data(), timeout: Duration) async throws -> ProcessOutput {
        guard let executable = await CommandLineTool.locate("claude", alsoIn: ["\(URL.homeDirectory.path)/.claude/local"]) else { throw CorrectionError.claudeNotInstalled }
        return try await runProcess(
            executable, arguments, input: input, folder: try CommandLineTool.workFolder("claude"),
            environment: environment(from: ProcessInfo.processInfo.environment, executable: executable),
            timeout: timeout
        )
    }

    /// Set when AiCheck itself was started from Claude Code, which would then take this for a nested session.
    private static let sessionVariables: Set = ["CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT", "CLAUDE_CODE_SESSION_ID", "CLAUDE_CODE_SSE_PORT"]

    /// Keeps API keys: which sign-in method Claude Code uses is up to the user, and Settings shows it.
    static func environment(from base: [String: String], executable: URL) -> [String: String] {
        var result = base.filter { !sessionVariables.contains($0.key) }
        result["PATH"] = CommandLineTool.searchPath(for: executable)
        // No update checks or telemetry on every correction: it starts noticeably faster.
        result["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] = "1"
        return result
    }
}
