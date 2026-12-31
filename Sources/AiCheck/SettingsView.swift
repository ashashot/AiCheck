import AiCheckCore
import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    let settings: AppSettings
    let models: ModelAvailability
    let shortcut: GlobalShortcut
    @State private var isTrusted = SelectionBridge.isTrusted

    var body: some View {
        Form {
            if !isTrusted { AccessSection() }
            GeneralSection(settings: settings, shortcut: shortcut)
            LayoutSection(settings: settings)
            PresetSection(settings: settings)
            FixSection(settings: settings)
            ModelSection(settings: settings, models: models)
            if Support.donationURL != nil { SupportSection() }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        // The standard secondary color is too faint on glass.
        .foregroundStyle(.primary, .primary.opacity(0.7))
        .task {
            // macOS doesn't announce the change.
            while !Task.isCancelled {
                isTrusted = SelectionBridge.isTrusted
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

/// Appears only while macOS doesn't let AiCheck press ⌘C and ⌘V.
private struct AccessSection: View {
    var body: some View {
        Section {
            LabeledContent {
                Button("Allow…") { SelectionBridge.requestAccess() }
                    .buttonStyle(.glassProminent)
            } label: {
                Label("Permission needed", systemImage: "exclamationmark.triangle.fill")
                Text("AiCheck needs it to read and replace the text you select. Turn on AiCheck in System Settings → Privacy & Security → \(SelectionBridge.accessSectionName).")
            }
        }
    }
}

private struct SupportSection: View {
    var body: some View {
        Section("Support") {
            LabeledContent {
                Button("Support AiCheck", action: Support.openDonationPage)
            } label: {
                Text("AiCheck is free and open source")
                Text("If you like, you can support its development. This opens a Stripe page in your browser.")
            }
        }
    }
}

private struct GeneralSection: View {
    @Bindable var settings: AppSettings
    let shortcut: GlobalShortcut
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Section("General") {
            LabeledContent {
                ShortcutRecorder(settings: settings, shortcut: shortcut)
            } label: {
                Text("Shortcut")
                Text("Press it twice to undo the last correction. Use at least two modifiers, such as ⌃⌥.")
                if !shortcut.isRegistered {
                    Text("Another app uses this shortcut. Choose a different one.").foregroundStyle(.red)
                }
            }
            Toggle(isOn: $settings.showsPopup) {
                Text("Show popup before replacing")
                Text("Review the corrected text, regenerate it, then replace. When off, the selection is replaced right away.")
            }
            Toggle(isOn: Binding { opensAtLogin } set: { setOpensAtLogin($0) }) {
                Text("Open at login")
                if let loginError { Text(loginError).foregroundStyle(.red) }
            }
        }
    }

    private func setOpensAtLogin(_ isOn: Bool) {
        do {
            try isOn ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}

private struct ShortcutRecorder: View {
    let settings: AppSettings
    let shortcut: GlobalShortcut
    @State private var monitor: Any?

    var body: some View {
        Button {
            monitor == nil ? start() : stop()
        } label: {
            Text(monitor == nil ? settings.shortcut.title : "Press new keys…").frame(minWidth: 110)
        }
        .help("Click, then press the new shortcut. Esc keeps the current one.")
        .onDisappear(perform: stop)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    private func start() {
        // Otherwise pressing the current shortcut would start a correction.
        shortcut.unregister()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if let new = Shortcut(event: event) {
                settings.shortcut = new
                stop()
            } else if event.keyCode == 53 { // Esc
                stop()
            } else {
                NSSound.beep()
            }
            return nil
        }
    }

    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        shortcut.register(settings.shortcut)
    }
}

private struct LayoutSection: View {
    @Bindable var settings: AppSettings
    @State private var hasSeveralLayouts = true

    var body: some View {
        Section("Keyboard layout") {
            Picker(selection: $settings.layoutHelp) {
                ForEach(LayoutHelp.allCases) { Text($0.title).tag($0) }
            } label: {
                Text("When I type in the wrong layout")
                Text(details)
                if !hasSeveralLayouts {
                    Text("Only one supported layout is on. Add another in System Settings → Keyboard → Input Sources.")
                        .foregroundStyle(.red)
                }
            }
            if settings.layoutHelp == .fix {
                LabeledContent {
                    Menu("\(installedApps.count) apps") {
                        Section("Choose an app to remove it") {
                            ForEach(installedApps, id: \.id) { id, name in
                                Button(name) { settings.signalOnlyApps.removeAll { $0 == id } }
                            }
                        }
                        Button("Add App…", action: addApp)
                    }
                    .fixedSize()
                } label: {
                    Text("Only play a sound in")
                    Text("For apps where changed text could do harm, such as terminals.")
                }
            }
            if !settings.layoutExceptions.isEmpty {
                LabeledContent {
                    Button("Clear") { settings.layoutExceptions = [] }
                } label: {
                    Text("Words never changed")
                    Text(settings.layoutExceptions.sorted().joined(separator: ", ")).lineLimit(2)
                }
            }
        }
        .onAppear { hasSeveralLayouts = InputSources.layouts().count > 1 }
    }

    private var details: String {
        switch settings.layoutHelp {
        case .off: "AiCheck can notice that “ghbdtn” should be “привет”. For this it watches the word you are typing."
        case .signal: "You hear a sound after a few letters. Words are checked on this Mac and never stored."
        case .fix: "The word is retyped and the layout switched when you press Space. Press \(settings.shortcut.title) twice to undo. Words are checked on this Mac; only those you undo are remembered."
        }
    }

    /// The list also holds common terminals this Mac doesn't have.
    private var installedApps: [(id: String, name: String)] {
        settings.signalOnlyApps.compactMap { id in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
                .map { (id, FileManager.default.displayName(atPath: $0.path)) }
        }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications")
        guard panel.runModal() == .OK, let id = panel.url.flatMap(Bundle.init)?.bundleIdentifier,
              !settings.signalOnlyApps.contains(id)
        else { return }
        settings.signalOnlyApps.append(id)
    }
}

private struct PresetSection: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Section("Preset") {
            Picker("Preset", selection: $settings.preset) {
                ForEach(Preset.allCases) { preset in
                    HStack(spacing: 10) {
                        Image(systemName: preset.symbol)
                            .font(.title3)
                            .foregroundStyle(.tint)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(preset.title)
                            Text(preset.summary).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                    .tag(preset)
                }
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
        }
    }
}

private struct FixSection: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Section("Fix errors") {
            Picker(selection: $settings.fixEngine) {
                ForEach(FixEngine.allCases) { Text($0.title).tag($0) }
            } label: {
                Text("Correct with")
                Text(details)
            }
            .pickerStyle(.segmented)
        }
    }

    private var details: String {
        switch settings.fixEngine {
        case .builtIn: "Instant and offline: Russian text never leaves this Mac. Other languages use the AI model below."
        case .model: "Every correction uses the AI model below."
        }
    }
}

private struct ModelSection: View {
    @Bindable var settings: AppSettings
    let models: ModelAvailability

    var body: some View {
        Section {
            Picker("AI model", selection: $settings.provider) {
                ForEach(Provider.allCases) { provider in
                    ProviderLabel(provider: provider, models: models).padding(.vertical, 2).tag(provider)
                }
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            // Something may have been installed or started since Settings was last open.
            .task { await models.refresh() }

            switch settings.provider {
            case .claude: ClaudeRows(settings: settings, models: models)
            case .codex: CodexRows(settings: settings, models: models)
            case .ollama: OllamaRows(settings: settings, models: models)
            case .gemma: GemmaRow(models: models)
            }
        } header: {
            Text("AI model")
        } footer: {
            Text("Used for the Friendly and Professional presets, for Regenerate, and for languages the built-in correction doesn't know.")
        }
    }
}

private struct ProviderLabel: View {
    let provider: Provider
    let models: ModelAvailability

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(provider.title)
                if models.isReady(provider) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .accessibilityLabel("Ready")
                }
            }
            Text(details).font(.callout).foregroundStyle(.secondary)
        }
    }

    private var details: String {
        switch provider {
        case .claude:
            switch models.claude {
            case nil: "Checking…"
            case .signedIn(_, nil): "Best quality. Uses your Anthropic API account."
            case .signedIn: "Best quality. Uses your Claude subscription."
            case .signedOut: "Claude Code found on this Mac. Sign in to use it."
            case .notInstalled: "Best quality, but needs Claude Code and a Claude account."
            }
        case .codex:
            switch models.codex {
            case nil: "Checking…"
            case .chatGPT: "High quality. Uses your ChatGPT plan."
            case .apiKey: "High quality. Uses your OpenAI API key."
            case .signedOut: "Found on this Mac. Sign in to use your ChatGPT plan."
            case .notInstalled: "High quality, but needs Codex and a ChatGPT plan."
            }
        case .ollama:
            switch models.ollamaModels?.count {
            case nil: "Checking…"
            case 0: "Not running, or not installed on this Mac."
            case 1: "Found 1 model on this Mac."
            case let count?: "Found \(count) models on this Mac."
            }
        case .gemma:
            models.gemma == .ready
                ? "Runs inside AiCheck, offline."
                : "Free and offline. One download, nothing else to install."
        }
    }
}

private struct ClaudeRows: View {
    @Bindable var settings: AppSettings
    let models: ModelAvailability

    var body: some View {
        AccountRow(
            details: details, isChecking: models.claude == nil, isSignedIn: models.isReady(.claude),
            download: models.claude == .notInstalled
                ? ("Get Claude Code", URL(string: "https://claude.com/claude-code")!) : nil,
            signIns: [
                ("With a Claude Subscription…", { try await ClaudeAccount.signIn() }),
                ("For API Billing…", { try await ClaudeAccount.signIn(forAPIBilling: true) }),
            ],
            refresh: models.refreshClaude
        )
        Picker("Model", selection: $settings.claudeModel) {
            ForEach(ClaudeEngine.Model.allCases) { Text($0.title).tag($0) }
        }
    }

    private var details: String {
        switch models.claude {
        case nil: "Checking…"
        case .notInstalled: "AiCheck runs Claude through Claude Code, which isn't installed."
        case .signedOut: "Sign in to Claude Code with your subscription or for API billing."
        case .signedIn(let email, let plan):
            [email, plan.map { "\($0.capitalized) plan" } ?? "The Anthropic API bills every request"].compactMap(\.self).joined(separator: " · ")
        }
    }
}

private struct CodexRows: View {
    @Bindable var settings: AppSettings
    let models: ModelAvailability

    var body: some View {
        AccountRow(
            details: details, isChecking: models.codex == nil, isSignedIn: models.isReady(.codex),
            download: models.codex == .notInstalled
                ? ("Get Codex", URL(string: "https://developers.openai.com/codex/cli")!) : nil,
            signIns: [("Sign In…", CodexAccount.signIn)], refresh: models.refreshCodex
        )
        Picker("Model", selection: $settings.codexModel) {
            Text("Automatic").tag("")
            // Keeps a saved model visible while the list is loading or after OpenAI retired the model.
            if !settings.codexModel.isEmpty, !models.codexModels.contains(where: { $0.id == settings.codexModel }) {
                Text(settings.codexModel).tag(settings.codexModel)
            }
            ForEach(models.codexModels) { Text($0.title).tag($0.id) }
        }
    }

    private var details: String {
        switch models.codex {
        case nil: "Checking…"
        case .notInstalled: "AiCheck uses your ChatGPT plan through Codex, which isn't installed."
        case .signedOut: "Sign in to use your ChatGPT plan."
        case .chatGPT: "Uses your ChatGPT plan."
        case .apiKey: "Codex uses an API key, so OpenAI bills every request."
        }
    }
}

/// Sign-in through the service's own program, which opens the browser.
private struct AccountRow: View {
    let details: String
    let isChecking: Bool
    let isSignedIn: Bool
    /// Set when that program isn't installed.
    let download: (title: String, url: URL)?
    let signIns: [(title: String, action: () async throws -> Void)]
    let refresh: () async -> Void
    @State private var signingIn: Task<Void, Never>?
    @State private var signInError: String?

    var body: some View {
        LabeledContent {
            if let signingIn {
                ProgressView().controlSize(.small)
                Button("Cancel", action: signingIn.cancel)
            } else if isChecking {
                ProgressView().controlSize(.small)
            } else if let download {
                Link(download.title, destination: download.url)
            } else if isSignedIn {
                Text("Signed in")
            } else {
                if signIns.count == 1 {
                    Button(signIns[0].title) { start(signIns[0].action) }
                } else {
                    Menu("Sign In") {
                        ForEach(signIns, id: \.title) { way in Button(way.title) { start(way.action) } }
                    }
                    .fixedSize()
                }
            }
        } label: {
            Text("Account")
            Text(signingIn == nil ? details : "Finish signing in in your browser.")
            if let signInError { Text(signInError).foregroundStyle(.red) }
        }
        .onDisappear { signingIn?.cancel() }
    }

    private func start(_ signIn: @escaping () async throws -> Void) {
        signInError = nil
        signingIn = Task {
            do {
                try await signIn()
            } catch is CancellationError {
                // The user changed their mind.
            } catch {
                signInError = error.localizedDescription
            }
            await refresh()
            signingIn = nil
        }
    }
}

private struct OllamaRows: View {
    @Bindable var settings: AppSettings
    let models: ModelAvailability

    private var installed: [OllamaModel] { models.ollamaModels ?? [] }

    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                Picker("Model", selection: $settings.ollamaModel) {
                    // Keeps a saved model visible while Ollama is off or after the model was removed.
                    if !installed.contains(where: { $0.name == settings.ollamaModel }) {
                        Text(settings.ollamaModel.isEmpty ? "Choose a model" : settings.ollamaModel).tag(settings.ollamaModel)
                    }
                    ForEach(installed) { model in
                        Text("\(model.name) (\(model.size.formatted(.byteCount(style: .file))))").tag(model.name)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 250, alignment: .trailing)
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await models.refreshOllama() } }
                    .labelStyle(.iconOnly)
                    .help("Refresh the list of models")
            }
        } label: {
            Text("Model")
            if let error = models.ollamaError {
                Text(error).foregroundStyle(.red)
            } else {
                Text("Runs on this Mac. Your text stays on it.")
            }
        }
    }
}

private struct GemmaRow: View {
    let models: ModelAvailability
    @State private var confirmsRemoval = false

    private static let size = GemmaModel.size.formatted(.byteCount(style: .file))

    var body: some View {
        LabeledContent {
            switch models.gemma {
            case .notDownloaded:
                Button("Download \(Self.size)", action: models.downloadGemma).buttonStyle(.glassProminent)
            case .downloading(let fraction):
                ProgressView(value: fraction).frame(width: 120).accessibilityLabel("Download progress")
                Text(fraction, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                Button("Cancel", action: models.cancelDownload)
            case .checking:
                ProgressView().controlSize(.small)
            case .ready:
                Button("Remove…") { confirmsRemoval = true }
            }
        } label: {
            Text("Gemma 4 E2B")
            Text(details)
            if let error = models.gemmaError { Text(error).foregroundStyle(.red) }
        }
        .confirmationDialog("Remove Gemma from this Mac?", isPresented: $confirmsRemoval) {
            Button("Remove", role: .destructive, action: models.removeGemma)
        } message: {
            Text("This frees \(Self.size). You can download it again at any time.")
        }
    }

    private var details: String {
        switch models.gemma {
        case .notDownloaded: "Uses about 3.5 GB of memory while it works. Your text stays on this Mac."
        case .downloading: "You can close Settings. The download continues."
        case .checking: "Checking the download…"
        case .ready: "Downloaded. Your text stays on this Mac."
        }
    }
}
