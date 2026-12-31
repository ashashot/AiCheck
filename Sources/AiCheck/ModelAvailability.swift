import AiCheckCore
import Foundation
import Observation

/// Which AI models this Mac can use right now.
@Observable
final class ModelAvailability {
    enum Gemma: Equatable {
        case notDownloaded
        case downloading(Double)
        case checking
        case ready
    }

    /// Nil while it is being checked.
    private(set) var claude: ClaudeAccount?
    /// Nil while it is being checked.
    private(set) var codex: CodexAccount?
    private(set) var codexModels: [CodexModel] = []
    /// Nil while it is being checked, empty when Ollama is off or has no models.
    private(set) var ollamaModels: [OllamaModel]?
    private(set) var ollamaError: String?
    private(set) var gemma: Gemma = GemmaModel.isInstalled ? .ready : .notDownloaded
    private(set) var gemmaError: String?
    @ObservationIgnored private var download: Task<Void, Never>?

    func isReady(_ provider: Provider) -> Bool {
        switch provider {
        case .claude: if case .signedIn = claude { true } else { false }
        case .codex: codex == .chatGPT || codex == .apiKey
        case .ollama: ollamaModels?.isEmpty == false
        case .gemma: gemma == .ready
        }
    }

    /// The best model that is already there, or Gemma, which only needs a download.
    var suggestion: Provider { Provider.allCases.first(where: isReady) ?? .gemma }

    func refresh() async {
        async let claude: Void = refreshClaude()
        async let codex: Void = refreshCodex()
        async let ollama: Void = refreshOllama()
        _ = await (claude, codex, ollama)
    }

    func refreshClaude() async {
        claude = await .current()
    }

    func refreshCodex() async {
        codex = await .current()
        if isReady(.codex) { codexModels = await CodexEngine.models() }
    }

    func refreshOllama() async {
        do {
            let models = try await OllamaEngine.installedModels()
            ollamaModels = models
            ollamaError = models.isEmpty ? "No models installed. Get one with: ollama pull qwen3.5:4b" : nil
        } catch is CancellationError {
        } catch {
            ollamaModels = []
            ollamaError = error.localizedDescription
        }
    }

    func downloadGemma() {
        guard download == nil else { return }
        gemmaError = nil
        gemma = .downloading(0)
        download = Task {
            do {
                try await GemmaModel.download { [weak self] fraction in
                    Task { @MainActor in self?.showProgress(fraction) }
                }
                gemma = .ready
            } catch {
                gemma = .notDownloaded
                if !(error is CancellationError) { gemmaError = error.localizedDescription }
            }
            download = nil
        }
    }

    func cancelDownload() {
        download?.cancel()
    }

    func removeGemma() {
        do {
            try GemmaModel.remove()
            gemma = .notDownloaded
        } catch {
            gemmaError = error.localizedDescription
        }
    }

    private func showProgress(_ fraction: Double) {
        guard case .downloading = gemma else { return }
        gemma = fraction < 1 ? .downloading(fraction) : .checking
    }
}
