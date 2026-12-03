import AppKit
import SwiftUI

struct EditorCommandActions {
    let cut: () -> Void
    let copy: () -> Void
    let paste: () -> Void
    let delete: () -> Void
}

private struct EditorCommandActionsKey: FocusedValueKey {
    typealias Value = EditorCommandActions
}

extension FocusedValues {
    var editorCommandActions: EditorCommandActions? {
        get { self[EditorCommandActionsKey.self] }
        set { self[EditorCommandActionsKey.self] = newValue }
    }
}

private struct EditorCommands: Commands {
    @FocusedValue(\.editorCommandActions) private var actions

    var body: some Commands {
        CommandGroup(replacing: .pasteboard) {
            Button("Cut") { routeTextAction("cut:", fallback: actions?.cut) }
                .keyboardShortcut("x")
            Button("Copy") { routeTextAction("copy:", fallback: actions?.copy) }
                .keyboardShortcut("c")
            Button("Paste") { routeTextAction("paste:", fallback: actions?.paste) }
                .keyboardShortcut("v")
        }
        CommandGroup(after: .pasteboard) {
            Button("Delete") { routeTextAction("deleteBackward:", fallback: actions?.delete) }
                .keyboardShortcut(.delete, modifiers: [])
        }
    }

    private func routeTextAction(_ name: String, fallback: (() -> Void)?) {
        let selector = Selector(name)
        if NSApp.keyWindow?.firstResponder is NSTextView,
           NSApp.sendAction(selector, to: nil, from: nil) {
            return
        }
        fallback?()
    }
}

private struct ProjectCommands: Commands {
    @FocusedValue(\.projectCommandActions) private var actions

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Project") { actions?.newProject() }
                .keyboardShortcut("n")
            Button("Open…") { actions?.openProject() }
                .keyboardShortcut("o")
            Menu("Open Recent") {
                let recent = NSDocumentController.shared.recentDocumentURLs
                if recent.isEmpty {
                    Text("No Recent Projects")
                } else {
                    ForEach(recent, id: \.self) { url in
                        Button(url.deletingPathExtension().lastPathComponent) { actions?.openRecent(url) }
                    }
                    Divider()
                    Button("Clear Menu") { NSDocumentController.shared.clearRecentDocuments(nil) }
                }
            }
            Divider()
            Button("Close") { actions?.close() }
                .keyboardShortcut("w")
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save") { actions?.save() }
                .keyboardShortcut("s")
                .disabled(actions?.canSave != true)
            Button("Save As…") { actions?.saveAs() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(actions?.canSave != true)
            Button("Revert to Saved") { actions?.revert() }
                .disabled(actions?.canRevert != true)
        }
        CommandGroup(after: .saveItem) {
            Divider()
            Button("Export DMG…") { actions?.exportDMG() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(actions?.canExport != true)
        }
    }
}

@main
struct DMGDesignerApp: App {
    @NSApplicationDelegateAdaptor(DMGStudioApplicationDelegate.self) private var applicationDelegate

    var body: some Scene {
        WindowGroup("DMG Studio") {
            RootView()
        }
        .defaultSize(width: 1280, height: 820)
        .windowResizability(.contentMinSize)
        .commands {
            ProjectCommands()
            EditorCommands()
        }
    }
}

private struct RootView: View {
    @State private var session = ProjectSession()
    @State private var showingTemplates = true

    var body: some View {
        Group {
            if showingTemplates {
                TemplateGalleryView { template in
                    withAnimation(.easeInOut(duration: 0.18)) {
                        if let document = session.document {
                            document.applyTemplate(template)
                        } else {
                            session.document = DesignDocument(template: template)
                        }
                        showingTemplates = false
                    }
                }
            } else if let document = session.document {
                DesignerView(document: document) {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        showingTemplates = true
                    }
                }
            }
        }
        .environment(session)
        // One switch for the whole app, sized by DesignerTokens; see DesignerSwitchToggleStyle.
        .toggleStyle(.designerSwitch)
        .background(WindowLifecycleInstaller(session: session))
        .focusedSceneValue(\.projectCommandActions, commandActions)
        .onOpenURL { url in
            session.requestReplacement(with: url) { opened in
                if opened { showingTemplates = false }
            }
        }
        .alert("DMG Studio", isPresented: Binding(
            get: { session.statusMessage != nil },
            set: { if !$0 { session.statusMessage = nil } }
        )) {
            Button("OK") { session.statusMessage = nil }
        } message: {
            Text(session.statusMessage ?? "")
        }
    }

    private var commandActions: ProjectCommandActions {
        ProjectCommandActions(
            newProject: {
                session.beginNewProject { began in
                    if began { showingTemplates = true }
                }
            },
            openProject: {
                session.chooseAndOpen { opened in
                    if opened { showingTemplates = false }
                }
            },
            openRecent: { url in
                session.requestReplacement(with: url) { opened in
                    if opened { showingTemplates = false }
                }
            },
            save: { _ = session.save() },
            saveAs: { _ = session.saveAs() },
            revert: session.revert,
            close: session.closeWindow,
            exportDMG: { session.exportDMG() },
            canSave: session.canSave,
            canRevert: session.canRevert,
            canExport: session.canExport
        )
    }
}
