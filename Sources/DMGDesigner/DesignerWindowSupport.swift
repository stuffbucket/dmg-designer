import AppKit
import SwiftUI

/// SwiftUI draws the window title in the toolbar itself, whatever AppKit's titleVisibility says; the
/// toolbar shows the editable project name instead.
struct HiddenToolbarTitle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.toolbar(removing: .title)
        } else {
            content
        }
    }
}

struct WindowIdentityConfigurator: NSViewRepresentable {
    let title: String
    let isEdited: Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        updateWindow(for: view)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        updateWindow(for: view)
    }

    private func updateWindow(for view: NSView) {
        DispatchQueue.main.async { [title, isEdited, weak view] in
            guard let window = view?.window else { return }
            let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            window.title = trimmedTitle.isEmpty ? "Untitled" : trimmedTitle
            window.isDocumentEdited = isEdited
            // The title still names the window in the Window menu and Mission Control; the toolbar
            // shows the editable project name instead.
            window.titleVisibility = .hidden
        }
    }
}
