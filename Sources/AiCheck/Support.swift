import AiCheckCore
import AppKit
import SwiftUI

/// The donation page. Its address is `AiCheckDonationURL` in Resources/Info.plist; while that is empty,
/// AiCheck shows nothing about donations.
enum Support {
    static let donationURL = (Bundle.main.object(forInfoDictionaryKey: "AiCheckDonationURL") as? String)
        .flatMap { URL(string: $0) }
        .flatMap { $0.scheme == "https" ? $0 : nil }

    static func openDonationPage() {
        if let donationURL { NSWorkspace.shared.open(donationURL) }
    }
}

/// Asks for a donation once, in the corner of the screen, without taking the keyboard.
final class SupportPromptController {
    private let settings: AppSettings
    private var panel: NSPanel?
    private var waiting: Task<Void, Never>?

    init(settings: AppSettings) {
        self.settings = settings
    }

    /// Call after a correction went into the user's text.
    func showIfDue() {
        waiting?.cancel()
        guard Support.donationURL != nil, isDue else { return }
        waiting = Task {
            // The user is still looking at the correction, and may be about to undo it.
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled, isDue { show() }
        }
    }

    /// Call when a correction or an undo starts, so that the two never overlap.
    func hide() {
        waiting?.cancel()
        panel?.close()
        panel = nil
    }

    private var isDue: Bool {
        SupportPrompt.isDue(
            corrections: settings.corrections, wasShown: settings.wasSupportPromptShown, isFirstLaunch: settings.isFirstLaunch
        )
    }

    private func show() {
        settings.wasSupportPromptShown = true
        let content = NSHostingView(rootView: SupportPromptView(
            support: { [weak self] in
                self?.hide()
                Support.openDonationPage()
            },
            dismiss: { [weak self] in self?.hide() }
        ))
        let size = content.fittingSize
        let area = NSScreen.main?.visibleFrame ?? .zero
        let panel = NSPanel(
            contentRect: NSRect(origin: NSPoint(x: area.maxX - size.width, y: area.maxY - size.height), size: size),
            styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false
        )
        panel.title = "Support AiCheck"
        panel.contentView = content
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.orderFrontRegardless()
        self.panel = panel
    }
}

private struct SupportPromptView: View {
    let support: () -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Is AiCheck useful to you?").font(.headline)
                Text("It's free and open source. If you like, you can support its development.")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button("Not now", action: dismiss).buttonStyle(.glass)
                Button("Support", action: support).buttonStyle(.glassProminent)
            }
        }
        .padding(16)
        .frame(width: 300)
        // The tint keeps the text readable over a busy background.
        .glassEffect(
            .regular.tint(Color(nsColor: .windowBackgroundColor).opacity(0.55)),
            in: .rect(cornerRadius: 22)
        )
        // Room for the glass shadow.
        .padding(16)
    }
}
