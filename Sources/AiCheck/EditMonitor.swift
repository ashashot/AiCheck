import AppKit
import Carbon.HIToolbox

/// Notices whether the user has changed any text since a correction. It keeps that one fact only,
/// never which keys were pressed.
final class EditMonitor {
    private(set) var hasEdits = false
    private var monitor: Any?

    func start() {
        stop()
        hasEdits = false
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if Self.isEdit(event) { self?.hasEdits = true }
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private static func isEdit(_ event: NSEvent) -> Bool {
        if event.cgEvent?.getIntegerValueField(.eventSourceUserData) == SelectionBridge.eventMark { return false }
        let key = Int(event.keyCode)
        if event.modifierFlags.contains(.command) { return [kVK_ANSI_V, kVK_ANSI_X, kVK_ANSI_Z].contains(key) }
        return ![
            kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow,
            kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown, kVK_Escape,
        ].contains(key)
    }
}
