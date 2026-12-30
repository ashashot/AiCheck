import AiCheckCore
import AppKit
import SwiftUI

struct PopupActions {
    let regenerate: () -> Void
    let changePreset: (Preset) -> Void
    let copy: () -> Void
    let replace: () -> Void
    let openSettings: () -> Void
    let cancel: () -> Void
}

/// Takes the keyboard without activating AiCheck, so the user's app keeps its selection.
private final class PopupPanel: NSPanel {
    var onCancel: () -> Void = {}

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) { onCancel() }
}

final class PopupController {
    private static let size = NSSize(width: 500, height: 320)
    private var panel: PopupPanel?

    func show(_ session: CorrectionSession, actions: PopupActions) {
        close()
        let panel = PopupPanel(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.nonactivatingPanel, .borderless, .resizable],
            backing: .buffered, defer: false
        )
        panel.title = "AiCheck"
        // The window itself is invisible: only the glass shapes and their own shadows are drawn.
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow
        panel.contentMinSize = NSSize(width: 460, height: 240)
        panel.onCancel = actions.cancel

        let content = NSHostingView(rootView: PopupView(session: session, actions: actions))
        content.sizingOptions = []
        panel.contentView = content
        panel.setFrameOrigin(.nearPointer(for: panel.frame.size))
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel
    }

    func close() {
        panel?.close()
        panel = nil
    }
}

extension NSPoint {
    /// Just below the pointer, moved as needed to stay on its screen.
    static func nearPointer(for size: NSSize) -> NSPoint {
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
        let area = (screen?.visibleFrame ?? .zero).insetBy(dx: 8, dy: 8)
        return NSPoint(
            x: max(area.minX, min(pointer.x - 24, area.maxX - size.width)),
            y: max(area.minY, min(pointer.y - size.height - 14, area.maxY - size.height))
        )
    }
}

/// Three layers of glass: presets, the text, and the actions.
struct PopupView: View {
    let session: CorrectionSession
    let actions: PopupActions

    var body: some View {
        GlassEffectContainer(spacing: 6) {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    PresetBar(selection: session.preset, onSelect: actions.changePreset)
                    Spacer(minLength: 0)
                    Button("Close", systemImage: "xmark", role: .cancel, action: actions.cancel)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                        .help("Close without changes (Esc)")
                }

                PopupContent(original: session.original, state: session.state, openSettings: actions.openSettings)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(.rect(cornerRadius: 22))
                    // The tint keeps the text readable over a busy background.
                    .glassEffect(
                        .regular.tint(Color(nsColor: .windowBackgroundColor).opacity(0.55)),
                        in: .rect(cornerRadius: 22)
                    )

                ActionBar(engineName: session.engineName, state: session.state, actions: actions)
            }
            .controlSize(.large)
        }
        // Room for the glass shadows, which the window would otherwise cut off.
        .padding(16)
    }
}

private struct PresetBar: View {
    let selection: Preset
    let onSelect: (Preset) -> Void
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Preset.allCases) { preset in
                let isSelected = preset == selection
                Button {
                    withAnimation(.snappy(duration: 0.25)) { onSelect(preset) }
                } label: {
                    Label(preset.title, systemImage: preset.symbol)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background {
                            if isSelected {
                                Capsule().fill(.tint).matchedGeometryEffect(id: "selection", in: namespace)
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .help(preset.summary)
            }
        }
        .padding(4)
        .glassEffect(.regular.interactive())
    }
}

private struct ActionBar: View {
    let engineName: String
    let state: CorrectionSession.State
    let actions: PopupActions

    private var isReady: Bool { if case .ready = state { true } else { false } }
    private var hasFailed: Bool { if case .failed = state { true } else { false } }

    var body: some View {
        HStack(spacing: 10) {
            Button(hasFailed ? "Try Again" : "Regenerate", systemImage: "arrow.clockwise", action: actions.regenerate)
                .keyboardShortcut("r")
                .disabled(state == .working)
                .help("Get another version from the AI model (⌘R)")
            Text(engineName)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .help("What corrected the text")
            Spacer(minLength: 0)
            Button("Copy", systemImage: "doc.on.doc", action: actions.copy)
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(!isReady)
                .help("Copy the corrected text (⇧⌘C)")
            Button("Replace", systemImage: "checkmark", action: actions.replace)
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!isReady)
                .help("Replace the selected text (Return)")
        }
        .buttonStyle(.glass)
    }
}

private struct PopupContent: View {
    let original: String
    let state: CorrectionSession.State
    let openSettings: () -> Void

    var body: some View {
        switch state {
        case .working:
            ZStack {
                PopupText(text: original).opacity(0.4).accessibilityHidden(true)
                ProgressView().controlSize(.small).accessibilityLabel("Correcting")
            }
        case .ready(let text):
            PopupText(text: text).textSelection(.enabled)
                .safeAreaInset(edge: .bottom) {
                    // Otherwise an unchanged text looks as if nothing had happened.
                    if text == original {
                        Label("No errors found. The text is unchanged.", systemImage: "checkmark.circle")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 18)
                            .padding(.bottom, 12)
                    }
                }
        case .failed(let message, let needsSetup):
            ContentUnavailableView {
                Label("Couldn't correct the text", systemImage: "exclamationmark.triangle")
                    .font(.headline)
                    .foregroundStyle(.primary)
            } description: {
                Text(message).textSelection(.enabled)
            } actions: {
                if needsSetup { Button("Open Settings", action: openSettings) }
            }
        }
    }
}

private struct PopupText: View {
    let text: String

    var body: some View {
        ScrollView {
            Text(text)
                .font(.system(size: 15))
                .lineSpacing(3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
        }
    }
}
