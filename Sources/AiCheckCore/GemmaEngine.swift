import CryptoKit
import Foundation
import Synchronization

/// The file with the Gemma model, which the user can download from Settings.
public enum GemmaModel {
    static let source = URL(string: "https://huggingface.co/unsloth/gemma-4-E2B-it-GGUF/resolve/0314792d7f1f7e229411f620751375812bb9faf2/gemma-4-E2B-it-Q4_K_M.gguf")!
    public static let size: Int64 = 3_106_738_272
    static let sha256 = "740185b21d22ceb83a11c3aa62ad5842ef32c70f6096d756bbee85a1e4ec34b8"
    public static let file = URL.applicationSupportDirectory.appending(path: "AiCheck/models/gemma-4-E2B-it-Q4_K_M.gguf")

    public static var isInstalled: Bool {
        (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) == size
    }

    /// Downloads the model and checks that it arrived intact. After a failure or cancellation the next
    /// call continues where this one stopped, as long as the app keeps running.
    public static func download(onProgress: @escaping @Sendable (Double) -> Void) async throws {
        var folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)

        let free = try folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage ?? .max
        guard free > size + 1_000_000_000 else {
            throw CorrectionError.engine("Not enough free space. Gemma needs \((size + 1_000_000_000).formatted(.byteCount(style: .file))).")
        }

        let temporary = try await fetch(onProgress: onProgress)
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard try await checksum(of: temporary) == sha256 else {
            throw CorrectionError.engine("The download was damaged. Try again.")
        }
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: temporary, to: file)
    }

    public static func remove() throws {
        try FileManager.default.removeItem(at: file)
    }

    private static let resumeData = Mutex<Data?>(nil)

    private static func fetch(onProgress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let delegate = DownloadDelegate(onProgress: onProgress)
        let resume = resumeData.withLock { data in
            defer { data = nil }
            return data
        }
        do {
            let (url, response) = if let resume {
                try await URLSession.shared.download(resumeFrom: resume, delegate: delegate)
            } else {
                try await URLSession.shared.download(from: source, delegate: delegate)
            }
            // The system deletes its temporary file as soon as this function returns.
            let kept = file.appendingPathExtension("download")
            try? FileManager.default.removeItem(at: kept)
            guard let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else {
                throw CorrectionError.engine("The download server isn't available. Try again later.")
            }
            try FileManager.default.moveItem(at: url, to: kept)
            return kept
        } catch let error as URLError {
            resumeData.withLock { $0 = error.downloadTaskResumeData }
            if error.code == .cancelled { throw CancellationError() }
            throw CorrectionError.engine("The download stopped: \(error.localizedDescription) Try again to continue.")
        }
    }

    @concurrent static func checksum(of file: URL) async throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let data = try handle.read(upToCount: 8 << 20), !data.isEmpty {
            try Task.checkCancellation()
            hash.update(data: data)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// The async download API reports progress only through the task itself.
private final class DownloadDelegate: NSObject, URLSessionTaskDelegate {
    private let onProgress: @Sendable (Double) -> Void
    private let observation = Mutex<NSKeyValueObservation?>(nil)

    init(onProgress: @escaping @Sendable (Double) -> Void) { self.onProgress = onProgress }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        let onProgress = onProgress
        let new = task.progress.observe(\.fractionCompleted) { progress, _ in onProgress(progress.fractionCompleted) }
        observation.withLock { $0 = new }
    }
}

/// Runs Gemma with the llama.cpp server that ships inside the app. The server starts with the first request,
/// listens only on this Mac, wants a random key, and stops after a while without work.
public actor GemmaEngine: CorrectionEngine {
    private struct Server {
        let process: Process
        /// The server lives as long as this stays open, so it can't outlive the app, even after a crash.
        let lifeline: Pipe
        let url: URL
        let key: String
    }

    private let executable: URL
    private let model: URL
    private let idleTime: Duration
    private var server: Server?
    private var starting: Task<Server, any Error>?
    private var activeRequests = 0
    private var stopping: Task<Void, Never>?

    /// Gemma takes about 3.5 GB of memory while it is loaded.
    public init(executable: URL, model: URL = GemmaModel.file, idleTime: Duration = .seconds(300)) {
        self.executable = executable
        self.model = model
        self.idleTime = idleTime
    }

    public func complete(system: String, user: String) async throws -> String {
        guard FileManager.default.fileExists(atPath: model.path) else { throw CorrectionError.gemmaNotDownloaded }
        stopping?.cancel()
        activeRequests += 1
        defer {
            activeRequests -= 1
            if activeRequests == 0 { stopWhenIdle() }
        }
        let server = try await runningServer()
        try Task.checkCancellation()

        var request = URLRequest(url: server.url.appending(path: "v1/chat/completions"), timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("Bearer \(server.key)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(ChatRequest(
            messages: [.init(role: "system", content: system), .init(role: "user", content: user)]
        ))
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            return try Self.answer(in: data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .timedOut: throw CorrectionError.timedOut
            default:
                stop()
                throw CorrectionError.engine("Gemma stopped unexpectedly. Try again.")
            }
        }
    }

    public func stop() {
        try? server?.lifeline.fileHandleForWriting.close()
        server = nil
    }

    static func answer(in data: Data, status: Int) throws -> String {
        guard status == 200, let choice = try? JSONDecoder().decode(ChatResponse.self, from: data).choices.first else {
            let error = try? JSONDecoder().decode(ErrorResponse.self, from: data).error
            if error?.type == "exceed_context_size_error" { throw CorrectionError.answerCutOff }
            throw CorrectionError.engine("Gemma: \(error?.message ?? "unexpected response")")
        }
        if choice.finishReason == "length" { throw CorrectionError.answerCutOff }
        return choice.message.content
    }

    private func stopWhenIdle() {
        stopping = Task {
            try? await Task.sleep(for: idleTime)
            if !Task.isCancelled { stop() }
        }
    }

    private func runningServer() async throws -> Server {
        if let server, server.process.isRunning { return server }
        // Requests that arrive while the model is loading wait for the same server.
        let starting = starting ?? Task { [executable, model] in try await Self.launch(executable, model) }
        self.starting = starting
        defer { self.starting = nil }
        let server = try await starting.value
        self.server = server
        return server
    }

    private static func launch(_ executable: URL, _ model: URL) async throws -> Server {
        let port = try freePort(), key = UUID().uuidString
        let process = Process(), lifeline = Pipe()
        process.executableURL = URL(filePath: "/bin/sh")
        // Stops the server when the lifeline closes, and ends when the server does.
        process.arguments = [
            "-c", #"exec 3<&0; "$0" "$@" & pid=$!; { read -r _ <&3; kill "$pid"; } & wait "$pid""#, executable.path,
            "-m", model.path, "--offline", "--host", "127.0.0.1", "--port", "\(port)",
            "--no-webui", "--no-slots", "--log-disable", "-c", "8192", "-np", "1",
        ]
        // The key goes through the environment, so it never shows up in the process list.
        process.environment = ["LLAMA_API_KEY": key, "HOME": NSHomeDirectory(), "TMPDIR": NSTemporaryDirectory(), "PATH": "/usr/bin:/bin"]
        process.standardInput = lifeline
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()

        let server = Server(process: process, lifeline: lifeline, url: URL(string: "http://127.0.0.1:\(port)")!, key: key)
        let health = URLRequest(url: server.url.appending(path: "health"), timeoutInterval: 2)
        let deadline = ContinuousClock.now + .seconds(120)
        while process.isRunning, ContinuousClock.now < deadline {
            if let (_, response) = try? await URLSession.shared.data(for: health),
               (response as? HTTPURLResponse)?.statusCode == 200 {
                return server
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        try? lifeline.fileHandleForWriting.close()
        throw CorrectionError.engine("Gemma couldn't start. Your Mac may be low on memory.")
    }

    private static func freePort() throws -> UInt16 {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(descriptor) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = UInt32(INADDR_LOOPBACK).bigEndian
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let isBound = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, length) == 0 && getsockname(descriptor, $0, &length) == 0
            }
        }
        guard isBound else { throw CorrectionError.engine("Gemma couldn't start.") }
        return UInt16(bigEndian: address.sin_port)
    }

    private struct ChatRequest: Encodable {
        let messages: [Message]
        var temperature = 0.2
        /// Reasoning makes a correction many times slower and no better.
        var chat_template_kwargs = ["enable_thinking": false]
    }

    private struct Message: Codable {
        let role: String
        let content: String
    }

    private struct ChatResponse: Decodable {
        struct Choice: Decodable {
            let message: Message
            let finishReason: String?

            enum CodingKeys: String, CodingKey {
                case message
                case finishReason = "finish_reason"
            }
        }
        let choices: [Choice]
    }

    private struct ErrorResponse: Decodable {
        struct Details: Decodable {
            let message: String
            let type: String?
        }
        let error: Details
    }
}
