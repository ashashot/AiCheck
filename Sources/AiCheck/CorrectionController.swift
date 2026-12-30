import AiCheckCore
import AppKit
import Observation

/// One selected text on its way to being corrected.
@Observable
final class CorrectionSession {
    enum State: Equatable {
        case working
        case ready(String)
        case failed(String)
    }

    let original: String
    let modelName: String
    @ObservationIgnored let app: NSRunningApplication?
    var preset: Preset
    var state = State.working

    init(original: String, app: NSRunningApplication?, preset: Preset, modelName: String) {
        self.original = original
        self.app = app
        self.preset = preset
        self.modelName = modelName
    }

    var result: String? {
        if case .ready(let text) = state { text } else { nil }
    }
}

/// Shortcut → selection → model → popup or replacement.
final class CorrectionController {
    private let settings: AppSettings
    private let onMissingAccess: () -> Void
    private let selection = SelectionBridge()
    private let popup = PopupController()
    private let hud = HUD()
    private var work: Task<Void, Never>?

    init(settings: AppSettings, onMissingAccess: @escaping () -> Void) {
        self.settings = settings
        self.onMissingAccess = onMissingAccess
    }

    func correctSelection() {
        guard SelectionBridge.isTrusted else { return onMissingAccess() }
        guard !selection.isBusy else { return }
        work?.cancel()
        hud.hide()
        popup.close()

        let app = NSWorkspace.shared.frontmostApplication
        work = Task {
            guard let text = await selection.copySelection() else {
                hud.show("Select some text first", symbol: "text.cursor", for: .seconds(2))
                return
            }
            let session = CorrectionSession(
                original: text, app: app, preset: settings.preset, modelName: settings.modelName
            )
            if settings.showsPopup {
                present(session)
                await run(session)
            } else {
                await correctInPlace(session)
            }
        }
    }

    private func correctInPlace(_ session: CorrectionSession) async {
        hud.show("Correcting…")
        await run(session)
        guard !Task.isCancelled else { return }
        hud.hide()

        // An error, or a switch to another app meanwhile, needs the user's decision.
        let isSameApp = NSWorkspace.shared.frontmostApplication?.processIdentifier == session.app?.processIdentifier
        guard let result = session.result, isSameApp else { return present(session) }
        if result == session.original {
            hud.show("Nothing to correct", symbol: "checkmark", for: .seconds(2))
        } else {
            await paste(result, into: session.app)
        }
    }

    private func run(_ session: CorrectionSession, rejected: String? = nil) async {
        session.state = .working
        do {
            let correction = Correction(text: session.original, preset: session.preset, rejected: rejected)
            let result = try await settings.run(correction)
            if !Task.isCancelled { session.state = .ready(result) }
        } catch {
            if !Task.isCancelled { session.state = .failed(error.localizedDescription) }
        }
    }

    private func paste(_ text: String, into app: NSRunningApplication?) async {
        if await !selection.replaceSelection(with: text, in: app) {
            hud.show("Copied. Press ⌘V to paste", symbol: "doc.on.clipboard", for: .seconds(3))
        }
    }

    private func present(_ session: CorrectionSession) {
        popup.show(session, actions: PopupActions(
            regenerate: { [weak self] in self?.rerun(session, rejected: session.result) },
            changePreset: { [weak self] preset in
                session.preset = preset
                self?.rerun(session)
            },
            copy: { [weak self] in
                guard let self, let result = session.result else { return }
                selection.copy(result)
                popup.close()
                hud.show("Copied", symbol: "checkmark", for: .seconds(1.5))
            },
            replace: { [weak self] in
                guard let self, let result = session.result else { return }
                popup.close()
                work = Task { await self.paste(result, into: session.app) }
            },
            cancel: { [weak self] in
                self?.work?.cancel()
                self?.popup.close()
            }
        ))
    }

    private func rerun(_ session: CorrectionSession, rejected: String? = nil) {
        work?.cancel()
        work = Task { await run(session, rejected: rejected) }
    }
}
