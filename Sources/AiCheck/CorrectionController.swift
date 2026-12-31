import AiCheckCore
import AppKit
import Observation

/// One selected text on its way to being corrected.
@Observable
final class CorrectionSession {
    enum State: Equatable {
        case working
        case ready(String)
        case failed(String, needsSetup: Bool)
    }

    let original: String
    /// What produced, or is producing, the current version.
    var engineName = ""
    @ObservationIgnored let app: NSRunningApplication?
    var preset: Preset
    var state = State.working

    init(original: String, app: NSRunningApplication?, preset: Preset) {
        self.original = original
        self.app = app
        self.preset = preset
    }

    var result: String? {
        if case .ready(let text) = state { text } else { nil }
    }
}

/// A correction that was put into the user's text and can still be undone.
private struct Replacement {
    let original: String
    let app: NSRunningApplication?
}

/// Shortcut → selection → model → popup or replacement.
final class CorrectionController {
    private let settings: AppSettings
    private let layoutMonitor: LayoutMonitor
    private let openSettings: () -> Void
    private let selection = SelectionBridge()
    private let popup = PopupController()
    private let hud = HUD()
    private let edits = EditMonitor()
    private let supportPrompt: SupportPromptController
    private var work: Task<Void, Never>?
    private var lastPress: ContinuousClock.Instant?
    private var lastReplacement: Replacement?

    var canUndo: Bool { lastReplacement != nil || layoutMonitor.canRevert }

    init(settings: AppSettings, layoutMonitor: LayoutMonitor, openSettings: @escaping () -> Void) {
        self.settings = settings
        self.layoutMonitor = layoutMonitor
        self.openSettings = openSettings
        supportPrompt = SupportPromptController(settings: settings)
    }

    /// One press corrects the selection, two quick ones undo the last correction.
    /// The first press starts right away: waiting for a second one would slow down every correction.
    func shortcutPressed() {
        let now = ContinuousClock.now
        if let lastPress, now - lastPress < .milliseconds(500) {
            self.lastPress = nil
            undoLastCorrection()
        } else {
            lastPress = now
            correctSelection()
        }
    }

    func undoLastCorrection() {
        let started = work
        started?.cancel()
        popup.close()
        supportPrompt.hide()
        work = Task {
            // What the first press began may still be holding the clipboard.
            await started?.value
            popup.close()
            hud.hide()

            if layoutMonitor.canRevert {
                await selection.waitForModifierRelease()
                if layoutMonitor.revertLastFix() {
                    hud.show("Layout fix undone", symbol: "arrow.uturn.backward", for: .seconds(1.5))
                    return
                }
            }

            let front = NSWorkspace.shared.frontmostApplication
            guard let last = lastReplacement, last.app?.processIdentifier == front?.processIdentifier else {
                hud.show("Nothing to undo", symbol: "arrow.uturn.backward", for: .seconds(2))
                return
            }
            lastReplacement = nil
            settings.corrections = max(0, settings.corrections - 1)
            // After more typing ⌘Z would take back the typing, not the correction.
            if !edits.hasEdits, await selection.undo(in: last.app) {
                hud.show("Correction undone", symbol: "arrow.uturn.backward", for: .seconds(1.5))
            } else {
                selection.copy(last.original)
                hud.show("Original copied. Press ⌘V to paste", symbol: "doc.on.clipboard", for: .seconds(3))
            }
            edits.stop()
        }
    }

    private func correctSelection() {
        guard SelectionBridge.isTrusted else { return openSettings() }
        guard !selection.isBusy else { return }
        work?.cancel()
        hud.hide()
        popup.close()
        supportPrompt.hide()

        let app = NSWorkspace.shared.frontmostApplication
        work = Task {
            let selected = await selection.copySelection()
            guard !Task.isCancelled else { return }
            guard let text = selected else {
                hud.show("Select some text first", symbol: "text.cursor", for: .seconds(2))
                return
            }
            let session = CorrectionSession(
                original: text, app: app, preset: settings.preset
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
            await paste(result, for: session)
        }
    }

    private func run(_ session: CorrectionSession, rejected: String? = nil) async {
        session.state = .working
        do {
            let correction = Correction(text: session.original, preset: session.preset, rejected: rejected)
            session.engineName = settings.engineName(for: correction)
            let result = try await settings.run(correction)
            if !Task.isCancelled { session.state = .ready(result) }
        } catch {
            if !Task.isCancelled { session.state = .failed(
                error.localizedDescription, needsSetup: (error as? CorrectionError)?.needsSetup ?? false
            ) }
        }
    }

    private func paste(_ text: String, for session: CorrectionSession) async {
        edits.start()
        layoutMonitor.forgetFix()
        if await selection.replaceSelection(with: text, in: session.app) {
            lastReplacement = Replacement(original: session.original, app: session.app)
            settings.corrections += 1
            supportPrompt.showIfDue()
        } else {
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
                work = Task { await self.paste(result, for: session) }
            },
            openSettings: { [weak self] in
                self?.popup.close()
                self?.openSettings()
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
