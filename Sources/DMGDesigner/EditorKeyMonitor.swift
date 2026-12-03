import AppKit
import SwiftUI

/// Handles editor-window keys (Escape, arrow-key nudges) without requiring a SwiftUI control to own
/// keyboard focus. Keys typed into text (inline text editing, inspector fields) are left alone.
@MainActor
struct EditorKeyMonitor: NSViewRepresentable {
    /// Returns true when it handled the key; unhandled keys continue through the responder chain.
    let handle: (NSEvent) -> Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(handle: handle)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.hostView = view
        context.coordinator.install()
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.handle = handle
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.uninstall()
    }

    @MainActor
    final class Coordinator {
        weak var hostView: NSView?
        var handle: (NSEvent) -> Bool
        private var monitor: Any?

        init(handle: @escaping (NSEvent) -> Bool) {
            self.handle = handle
        }

        func install() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self,
                      let hostWindow = hostView?.window,
                      event.window === hostWindow else { return event }
                if hostWindow.firstResponder is NSTextView { return event }
                return handle(event) ? nil : event
            }
        }

        func uninstall() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }
    }
}

/// Arrow-key nudging: 1 px per press, or 5 px with Shift held.
enum CanvasNudge {
    static let step: Double = 1
    static let shiftStep: Double = 5

    /// The canvas offset for an arrow key (key codes 123–126) with no modifier or with only Shift.
    /// Returns nil for any other key or modifier combination, which the editor leaves alone.
    static func offset(keyCode: UInt16, modifierFlags: NSEvent.ModifierFlags) -> CGVector? {
        let modifiers = modifierFlags.intersection([.shift, .command, .option, .control])
        guard modifiers.isEmpty || modifiers == .shift else { return nil }
        let distance = modifiers == .shift ? shiftStep : step
        switch keyCode {
        case 123: return CGVector(dx: -distance, dy: 0)
        case 124: return CGVector(dx: distance, dy: 0)
        case 125: return CGVector(dx: 0, dy: distance)
        case 126: return CGVector(dx: 0, dy: -distance)
        default: return nil
        }
    }
}
