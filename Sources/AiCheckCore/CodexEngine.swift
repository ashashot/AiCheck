import Foundation

/// A model the user's Codex offers.
public struct CodexModel: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
}

/// Runs the user's own Codex, so requests count against their ChatGPT plan.
/// AiCheck never sees or stores the credentials.
public struct CodexEngine: CorrectionEngine {
    /// Empty for the model Codex itself would choose.
    let model: String

    public init(model: String) {
        self.model = model
    }

    public func complete(system: String, user: String) async throws -> String {
        // Codex takes its instructions only from a file.
        let instructions = try CommandLineTool.workFolder("codex").appending(path: "\(UUID().uuidString).md")
        try Data(system.utf8).write(to: instructions)
        defer { try? FileManager.default.removeItem(at: instructions) }

        let features = try await CodexCLI.run(["features", "list"], timeout: .seconds(20))
        // The text goes through stdin, so it never shows up in the process list.
        let output = try await CodexCLI.run(
            Self.arguments(
                model: model, instructions: instructions,
                features: Self.features(in: String(decoding: features.stdout, as: UTF8.self))
            ),
            input: Data(user.utf8),
            timeout: .seconds(120)
        )
        return try Self.answer(in: output)
    }

    /// Everything that lets Codex act instead of just answering. The text is not trusted: it must not be able
    /// to make Codex read files or use the user's connected apps.
    private static let unwanted: Set = [
        "shell_tool", "unified_exec", "code_mode_host", "apps", "plugins", "hooks", "memories", "goals", "multi_agent",
        "browser_use", "computer_use", "image_generation", "view_image", "tool_suggest", "sleep_tool",
    ]

    /// Codex refuses to start when told to turn off a feature it doesn't know, and versions differ.
    static func features(in list: String) -> [String] {
        list.split(whereSeparator: \.isNewline).compactMap { line in
            let columns = line.split(separator: " ")
            guard let name = columns.first.map(String.init), unwanted.contains(name), !columns.contains("removed") else { return nil }
            return name
        }
    }

    /// A bare completion: no tools, no user settings or rules, nothing saved to history.
    /// The read-only sandbox stays as a second barrier.
    static func arguments(model: String, instructions: URL, features: [String]) -> [String] {
        let path = instructions.path.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"")
        var settings = [
            "model_instructions_file=\"\(path)\"", "model_reasoning_effort=\"low\"",
            "approval_policy=\"never\"", "web_search=\"disabled\"",
        ]
        settings += features.map { "features.\($0)=false" }
        return ["exec", "--ephemeral", "--ignore-user-config", "--ignore-rules", "--skip-git-repo-check", "--sandbox", "read-only"]
            + (model.isEmpty ? [] : ["--model", model])
            + settings.flatMap { ["-c", $0] }
            + ["--json", "-"]
    }

    static func answer(in output: ProcessOutput) throws -> String {
        let events = output.stdout.split(separator: UInt8(ascii: "\n"))
            .compactMap { try? JSONDecoder().decode(Event.self, from: Data($0)) }
        // Items of the type "error" are only warnings.
        if let failure = events.last(where: { $0.type == "turn.failed" || $0.type == "error" }),
           !events.contains(where: { $0.type == "turn.completed" }) {
            throw CorrectionError.engine("Codex: \(failure.error?.message ?? failure.message ?? "unknown error")")
        }
        if let text = events.last(where: { $0.item?.type == "agent_message" })?.item?.text { return text }

        let details = String(decoding: output.stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if details.contains("Not logged in") { throw CorrectionError.codexSignedOut }
        throw CorrectionError.engine("Codex: \(details.isEmpty ? "unexpected response" : details)")
    }

    private struct Event: Decodable {
        struct Item: Decodable {
            let type: String
            let text: String?
        }
        struct Failure: Decodable { let message: String? }

        let type: String
        let item: Item?
        let message: String?
        let error: Failure?
    }

    /// The models to choose from, or none when this version of Codex can't list them.
    public static func models() async -> [CodexModel] {
        let output = try? await CodexCLI.run(["debug", "models"], timeout: .seconds(20))
        return output.map { models(in: $0.stdout) } ?? []
    }

    static func models(in data: Data) -> [CodexModel] {
        struct Catalog: Decodable {
            struct Model: Decodable {
                let slug: String
                let display_name: String?
                let visibility: String?
            }
            let models: [Model]
        }
        return ((try? JSONDecoder().decode(Catalog.self, from: data))?.models ?? [])
            .filter { $0.visibility == "list" }
            .map { CodexModel(id: $0.slug, title: $0.display_name ?? $0.slug) }
    }
}

/// The account Codex is signed in to.
public enum CodexAccount: Equatable, Sendable {
    case notInstalled
    case signedOut
    case chatGPT
    /// Billed by use, not covered by a ChatGPT plan.
    case apiKey

    public static func current() async -> CodexAccount {
        do {
            let output = try await CodexCLI.run(["login", "status"], timeout: .seconds(20))
            return parse(String(decoding: output.stdout + output.stderr, as: UTF8.self), status: output.status)
        } catch CorrectionError.codexNotInstalled {
            return .notInstalled
        } catch {
            return .signedOut
        }
    }

    /// Opens OpenAI's sign-in page in the browser and returns once the user has finished there.
    public static func signIn() async throws {
        let output = try await CodexCLI.run(["login"], timeout: .seconds(300))
        guard output.status == 0 else {
            throw CorrectionError.engine("Sign-in didn't finish. Try again.")
        }
    }

    static func parse(_ text: String, status: Int32) -> CodexAccount {
        guard status == 0, text.contains("Logged in") else { return .signedOut }
        return text.contains("API key") ? .apiKey : .chatGPT
    }
}

enum CodexCLI {
    static func run(_ arguments: [String], input: Data = Data(), timeout: Duration) async throws -> ProcessOutput {
        guard let executable = await CommandLineTool.locate("codex") else { throw CorrectionError.codexNotInstalled }
        return try await runProcess(
            executable, arguments, input: input, folder: try CommandLineTool.workFolder("codex"),
            environment: environment(from: ProcessInfo.processInfo.environment, executable: executable),
            timeout: timeout
        )
    }

    /// Drops API keys and other Codex variables: with a key present Codex would bill the API
    /// instead of using the ChatGPT plan.
    static func environment(from base: [String: String], executable: URL) -> [String: String] {
        var result = base.filter { key, _ in
            key == "CODEX_HOME" || !(key.hasPrefix("OPENAI_") || key.hasPrefix("CODEX_"))
        }
        result["PATH"] = CommandLineTool.searchPath(for: executable)
        return result
    }
}
