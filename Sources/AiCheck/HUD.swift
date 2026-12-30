import AppKit
import SwiftUI

/// A small message next to the pointer that never takes clicks or the keyboard.
final class HUD {
    private var panel: NSPanel?
    private var hiding: Task<Void, Never>?

    /// Without a symbol it shows progress; without a duration it stays until `hide()`.
    func show(_ message: String, symbol: String? = nil, for duration: Duration? = nil) {
        hide()
        let content = NSHostingView(rootView: HUDView(message: message, symbol: symbol))
        let size = content.fittingSize
        let panel = NSPanel(
            contentRect: NSRect(origin: .nearPointer(for: size), size: size),
            styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false
        )
        panel.contentView = content
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.orderFrontRegardless()
        self.panel = panel

        if let duration {
            hiding = Task {
                try? await Task.sleep(for: duration)
                if !Task.isCancelled { hide() }
            }
        }
    }

    func hide() {
        hiding?.cancel()
        panel?.close()
        panel = nil
    }
}

private struct HUDView: View {
    let message: String
    let symbol: String?

    var body: some View {
        HStack(spacing: 8) {
            if let symbol {
                Image(systemName: symbol).foregroundStyle(.secondary)
            } else {
                ProgressView().controlSize(.small)
            }
            Text(message)
        }
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .fixedSize()
        .glassEffect()
        // Room for the glass shadow.
        .padding(12)
    }
}
