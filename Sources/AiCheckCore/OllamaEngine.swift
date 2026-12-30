import Foundation

public struct OllamaModel: Identifiable, Equatable, Sendable {
    public let name: String
    /// Bytes on disk, close to the memory the model needs.
    public let size: Int64

    public var id: String { name }
}

/// Talks to the Ollama server on this Mac.
public struct OllamaEngine: CorrectionEngine {
    static let baseURL = URL(string: "http://127.0.0.1:11434")!

    let model: String

    public init(model: String) {
        self.model = model
    }

    /// The installed models that can generate text.
    public static func installedModels() async throws -> [OllamaModel] {
        let data = try await send(URLRequest(url: baseURL.appending(path: "api/tags"), timeoutInterval: 5))
        return try textModels(in: data)
    }

    static func textModels(in data: Data) throws -> [OllamaModel] {
        try JSONDecoder().decode(TagsResponse.self, from: data).models
            .filter { $0.capabilities?.contains("completion") ?? true }
            .map { OllamaModel(name: $0.name, size: $0.size) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func complete(system: String, user: String) async throws -> String {
        guard !model.isEmpty else { throw CorrectionError.noModelSelected }
        // Loading a large model from disk can take minutes, hence the long timeout.
        var request = URLRequest(url: Self.baseURL.appending(path: "api/chat"), timeoutInterval: 300)
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(ChatRequest(
            model: model,
            messages: [.init(role: "system", content: system), .init(role: "user", content: user)]
        ))
        return try Self.answer(in: await Self.send(request))
    }

    static func answer(in data: Data) throws -> String {
        let response = try JSONDecoder().decode(ChatResponse.self, from: data)
        if response.doneReason == "length" { throw CorrectionError.answerCutOff }
        return response.message.content
    }

    private static func send(_ request: URLRequest) async throws -> Data {
        let data: Data, response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .timedOut: throw CorrectionError.timedOut
            default: throw CorrectionError.ollamaNotRunning
            }
        }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            let message = try? JSONDecoder().decode(ErrorResponse.self, from: data).error
            throw CorrectionError.engine("Ollama: \(message ?? "unexpected response")")
        }
        return data
    }

    private struct TagsResponse: Decodable {
        struct Model: Decodable {
            let name: String
            let size: Int64
            let capabilities: [String]?
        }
        let models: [Model]
    }

    private struct ChatRequest: Encodable {
        let model: String
        let messages: [Message]
        var stream = false
        /// Reasoning makes a correction many times slower and no better.
        var think = false
        /// Report a text that doesn't fit instead of silently dropping its beginning.
        var truncate = false
        /// Models default to creative sampling, which makes small ones drift into other words and languages.
        var options = ["temperature": 0.2]
    }

    private struct Message: Codable {
        let role: String
        let content: String
    }

    private struct ChatResponse: Decodable {
        let message: Message
        let doneReason: String?

        enum CodingKeys: String, CodingKey {
            case message
            case doneReason = "done_reason"
        }
    }

    private struct ErrorResponse: Decodable {
        let error: String
    }
}
