import AiCheckCore
import AiCheckOffline
import Foundation
import Observation

enum Provider: String, CaseIterable, Identifiable {
    case claude, codex, ollama, gemma

    var id: Self { self }

    var title: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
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

/// What to do about a word typed in the wrong keyboard layout.
enum LayoutHelp: String, CaseIterable, Identifiable {
    case off, signal, fix

    var id: Self { self }

    var title: String {
        switch self {
        case .off: "Do nothing"
        case .signal: "Play a sound"
        case .fix: "Fix it automatically"
        }
    }
}

/// The user's choices, kept in UserDefaults.
@Observable
final class AppSettings {
    var fixEngine: FixEngine { didSet { defaults.set(fixEngine.rawValue, forKey: "fixEngine") } }
    var provider: Provider { didSet { defaults.set(provider.rawValue, forKey: "provider") } }
    var claudeModel: ClaudeEngine.Model { didSet { defaults.set(claudeModel.rawValue, forKey: "claudeModel") } }
    /// Empty for the model Codex itself would choose.
    var codexModel: String { didSet { defaults.set(codexModel, forKey: "codexModel") } }
    /// Empty until the user has chosen one.
    var ollamaModel: String { didSet { defaults.set(ollamaModel, forKey: "ollamaModel") } }
    var preset: Preset { didSet { defaults.set(preset.rawValue, forKey: "preset") } }
    var showsPopup: Bool { didSet { defaults.set(showsPopup, forKey: "showsPopup") } }
    var shortcut: Shortcut {
        didSet { defaults.set(try? JSONEncoder().encode(shortcut), forKey: "shortcut") }
    }

    /// Off until the user asks for it, because it has to watch typing.
    var layoutHelp: LayoutHelp { didSet { defaults.set(layoutHelp.rawValue, forKey: "layoutHelp") } }
    /// Bundle IDs of apps where a wrong layout is never fixed, only signaled.
    var signalOnlyApps: [String] { didSet { defaults.set(signalOnlyApps, forKey: "signalOnlyApps") } }
    /// Words whose fix the user took back.
    var layoutExceptions: Set<String> { didSet { defaults.set(layoutExceptions.sorted(), forKey: "layoutExceptions") } }

    /// Corrections that stayed in the user's text. Only decides when to show the support prompt; never sent anywhere.
    var corrections: Int { didSet { defaults.set(corrections, forKey: "corrections") } }
    var wasSupportPromptShown: Bool { didSet { defaults.set(wasSupportPromptShown, forKey: "wasSupportPromptShown") } }
    @ObservationIgnored let isFirstLaunch: Bool

    /// A changed command or password in a terminal can do harm.
    private static let terminals = [
        "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "net.kovidgoyal.kitty", "org.alacritty",
        "com.github.wez.wezterm", "dev.warp.Warp-Stable", "com.termius-dmg.mac", "com.mbx.ashterm",
    ]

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
        isFirstLaunch = defaults.string(forKey: "provider") == nil
        corrections = defaults.integer(forKey: "corrections")
        wasSupportPromptShown = defaults.bool(forKey: "wasSupportPromptShown")
        fixEngine = defaults.string(forKey: "fixEngine").flatMap(FixEngine.init) ?? .builtIn
        provider = defaults.string(forKey: "provider").flatMap(Provider.init) ?? .claude
        claudeModel = defaults.string(forKey: "claudeModel").flatMap(ClaudeEngine.Model.init) ?? .haiku
        codexModel = defaults.string(forKey: "codexModel") ?? ""
        ollamaModel = defaults.string(forKey: "ollamaModel") ?? ""
        preset = defaults.string(forKey: "preset").flatMap(Preset.init) ?? .fix
        showsPopup = defaults.bool(forKey: "showsPopup")
        layoutHelp = defaults.string(forKey: "layoutHelp").flatMap(LayoutHelp.init) ?? .off
        signalOnlyApps = defaults.stringArray(forKey: "signalOnlyApps") ?? Self.terminals
        layoutExceptions = Set(defaults.stringArray(forKey: "layoutExceptions") ?? [])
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
        case .codex: codexModel.isEmpty ? "Codex" : codexModel
        case .ollama: ollamaModel.isEmpty ? "Ollama" : ollamaModel
        case .gemma: "Gemma"
        }
    }

    func run(_ correction: Correction) async throws -> String {
        if usesBuiltIn(correction) { return try await builtIn.correct(correction.text) }
        return switch provider {
        case .claude: try await correction.run(with: ClaudeEngine(model: claudeModel))
        case .codex: try await correction.run(with: CodexEngine(model: codexModel))
        case .ollama: try await correction.run(with: OllamaEngine(model: ollamaModel))
        case .gemma: try await correction.run(with: gemma)
        }
    }
}
