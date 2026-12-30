import AiCheckCore
import AiCheckOffline
import Foundation
import Observation

enum Provider: String, CaseIterable, Identifiable {
    case claude, ollama, gemma

    var id: Self { self }

    var title: String {
        switch self {
        case .claude: "Claude"
        case .ollama: "Ollama"
        case .gemma: "Gemma"
        }
    }
}

/// What corrects errors. A new tone always needs an AI model.
enum FixEngine: String, CaseIterable, Identifiable {
    case builtIn, model

    var id: Self { self }

    var title: String {
        switch self {
        case .builtIn: "Built-in"
        case .model: "AI model"
        }
    }
}

/// The user's choices, kept in UserDefaults.
@Observable
final class AppSettings {
    var fixEngine: FixEngine { didSet { defaults.set(fixEngine.rawValue, forKey: "fixEngine") } }
    var provider: Provider { didSet { defaults.set(provider.rawValue, forKey: "provider") } }
    var claudeModel: ClaudeEngine.Model { didSet { defaults.set(claudeModel.rawValue, forKey: "claudeModel") } }
    /// Empty until the user has chosen one.
    var ollamaModel: String { didSet { defaults.set(ollamaModel, forKey: "ollamaModel") } }
    var preset: Preset { didSet { defaults.set(preset.rawValue, forKey: "preset") } }
    var showsPopup: Bool { didSet { defaults.set(showsPopup, forKey: "showsPopup") } }
    var shortcut: Shortcut {
        didSet { defaults.set(try? JSONEncoder().encode(shortcut), forKey: "shortcut") }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let gemma = GemmaEngine(
        executable: Bundle.main.bundleURL.appending(path: "Contents/Helpers/llama/llama-server")
    )
    @ObservationIgnored private let builtIn = RussianCorrector(
        folder: Bundle.main.resourceURL!.appending(path: "Models/ru", directoryHint: .isDirectory)
    )

    /// False until the user, or the first launch, has settled on an AI model.
    var hasProvider: Bool { defaults.string(forKey: "provider") != nil }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        fixEngine = defaults.string(forKey: "fixEngine").flatMap(FixEngine.init) ?? .builtIn
        provider = defaults.string(forKey: "provider").flatMap(Provider.init) ?? .claude
        claudeModel = defaults.string(forKey: "claudeModel").flatMap(ClaudeEngine.Model.init) ?? .haiku
        ollamaModel = defaults.string(forKey: "ollamaModel") ?? ""
        preset = defaults.string(forKey: "preset").flatMap(Preset.init) ?? .fix
        showsPopup = defaults.bool(forKey: "showsPopup")
        shortcut = defaults.data(forKey: "shortcut")
            .flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) }
            .flatMap { $0.isAllowed ? $0 : nil } ?? .standard
    }

    /// The built-in models always give the same answer, so another version has to come from the AI model.
    private func usesBuiltIn(_ correction: Correction) -> Bool {
        fixEngine == .builtIn && correction.preset == .fix && correction.rejected == nil
            && RussianCorrector.supports(correction.text)
    }

    func engineName(for correction: Correction) -> String {
        usesBuiltIn(correction) ? "Built-in" : modelName
    }

    var modelName: String {
        switch provider {
        case .claude: "Claude \(claudeModel.rawValue.capitalized)"
        case .ollama: ollamaModel.isEmpty ? "Ollama" : ollamaModel
        case .gemma: "Gemma"
        }
    }

    func run(_ correction: Correction) async throws -> String {
        if usesBuiltIn(correction) { return try await builtIn.correct(correction.text) }
        return switch provider {
        case .claude: try await correction.run(with: ClaudeEngine(model: claudeModel))
        case .ollama: try await correction.run(with: OllamaEngine(model: ollamaModel))
        case .gemma: try await correction.run(with: gemma)
        }
    }
}
