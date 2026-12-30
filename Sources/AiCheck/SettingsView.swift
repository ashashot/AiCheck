import AiCheckCore
import AppKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    let settings: AppSettings
    let shortcut: GlobalShortcut
    @State private var isTrusted = SelectionBridge.isTrusted

    var body: some View {
        Form {
            if !isTrusted { AccessSection() }
            GeneralSection(settings: settings, shortcut: shortcut)
            PresetSection(settings: settings)
            FixSection(settings: settings)
            ModelSection(settings: settings)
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

    var body: some View {
        Section("AI model") {
            Picker("Provider", selection: $settings.provider) {
                ForEach(Provider.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)

            switch settings.provider {
            case .claude: ClaudeRows(settings: settings)
            case .ollama: OllamaRows(settings: settings)
            }
        }
    }
}

private struct ClaudeRows: View {
    @Bindable var settings: AppSettings
    /// Nil while it is being checked.
    @State private var account: ClaudeAccount?
    @State private var signIn: Task<Void, Never>?
    @State private var signInError: String?

    var body: some View {
        LabeledContent {
            accountControl
        } label: {
            Text("Account")
            Text(accountDetails)
            if let signInError { Text(signInError).foregroundStyle(.red) }
        }
        .task { account = await .current() }
        .onDisappear { signIn?.cancel() }

        Picker("Model", selection: $settings.claudeModel) {
            ForEach(ClaudeEngine.Model.allCases) { Text($0.title).tag($0) }
        }
    }

    @ViewBuilder private var accountControl: some View {
        if signIn != nil {
            ProgressView().controlSize(.small)
            Button("Cancel") { signIn?.cancel() }
        } else {
            switch account {
            case nil: ProgressView().controlSize(.small)
            case .notInstalled: Link("Get Claude Code", destination: URL(string: "https://claude.com/claude-code")!)
            case .signedOut: Button("Sign In…", action: startSignIn)
            case .signedIn:
                Label {
                    Text("Signed in")
                } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
            }
        }
    }

    private var accountDetails: String {
        if signIn != nil { return "Finish signing in in your browser." }
        return switch account {
        case nil: "Checking…"
        case .notInstalled: "AiCheck uses your Claude subscription through Claude Code, which isn't installed."
        case .signedOut: "Sign in to use your Claude subscription."
        case .signedIn(let email, let plan):
            [email, plan.map { "\($0.capitalized) plan" }].compactMap(\.self).joined(separator: " · ")
        }
    }

    private func startSignIn() {
        signInError = nil
        signIn = Task {
            do {
                try await ClaudeAccount.signIn()
            } catch is CancellationError {
                // The user changed their mind.
            } catch {
                signInError = error.localizedDescription
            }
            account = await .current()
            signIn = nil
        }
    }
}

private struct OllamaRows: View {
    @Bindable var settings: AppSettings
    @State private var models: [OllamaModel] = []
    @State private var error: String?

    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                Picker("Model", selection: $settings.ollamaModel) {
                    // Keeps a saved model visible while Ollama is off or after the model was removed.
                    if !models.contains(where: { $0.name == settings.ollamaModel }) {
                        Text(settings.ollamaModel.isEmpty ? "Choose a model" : settings.ollamaModel).tag(settings.ollamaModel)
                    }
                    ForEach(models) { model in
                        Text("\(model.name) (\(model.size.formatted(.byteCount(style: .file))))").tag(model.name)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 250, alignment: .trailing)
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await load() } }
                    .labelStyle(.iconOnly)
                    .help("Refresh the list of models")
            }
        } label: {
            Text("Model")
            if let error {
                Text(error).foregroundStyle(.red)
            } else {
                Text("Runs on this Mac. Your text stays on it.")
            }
        }
        .task { await load() }
    }

    private func load() async {
        do {
            models = try await OllamaEngine.installedModels()
            error = models.isEmpty ? "No models installed. Get one with: ollama pull qwen3.5:4b" : nil
        } catch is CancellationError {
        } catch {
            self.error = error.localizedDescription
        }
    }
}
