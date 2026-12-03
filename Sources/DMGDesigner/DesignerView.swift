import AppKit
import SwiftUI

struct DesignerView: View {
    let document: DesignDocument
    let onShowTemplates: () -> Void

    var body: some View {
        DesignerEditorContent(document: document, onShowTemplates: onShowTemplates)
            .id(ObjectIdentifier(document))
    }
}

private struct DesignerEditorContent: View {
    @Bindable var document: DesignDocument
    let onShowTemplates: () -> Void
    @Environment(\.undoManager) private var undoManager
    @Environment(ProjectSession.self) private var projectSession

    @State private var editor: DesignerEditorState
    private let sidebarWidth: CGFloat = 220
    private let inspectorWidth: CGFloat = 320
    @AppStorage("canvasTool.content") private var contentToolOption: ContentToolOption = .application
    @AppStorage("canvasTool.artwork") private var artworkToolOption: ArtworkToolOption = .image
    @AppStorage("canvasTool.shape") private var shapeToolOption: ShapeToolOption = .rectangle
    @AppStorage("canvasTool.path") private var pathToolOption: PathToolOption = .arrow

    init(document: DesignDocument, onShowTemplates: @escaping () -> Void) {
        self.document = document
        self.onShowTemplates = onShowTemplates
        _editor = State(initialValue: DesignerEditorState(document: document))
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: sidebarWidth)
            Divider()
            canvasWorkspace
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            inspector
                .frame(width: inspectorWidth)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .toolbar {
            DesignerToolbarContent(
                projectName: editor.mutations.binding(\.projectName, actionName: "Rename Project"),
                onShowTemplates: onShowTemplates,
                onCaptureFinderWindow: { captureScreenshot(.finderWindow) },
                onCaptureOverallScene: { captureScreenshot(.overallScene) },
                onSave: saveDesign,
                onBuild: {
                    if document.sourceAppPath == nil || !document.hasReadableApplicationIcon {
                        editor.buildSheetPresented = true
                    } else {
                        projectSession.exportDMG()
                    }
                }
            )
        }
        .modifier(HiddenToolbarTitle())
        .toolbarBackground(Color(nsColor: .windowBackgroundColor), for: .windowToolbar)
        .toolbarBackground(.visible, for: .windowToolbar)
        .sheet(isPresented: $editor.buildSheetPresented, onDismiss: {
            guard editor.exportAfterBuildSheetDismisses else { return }
            editor.exportAfterBuildSheetDismisses = false
            projectSession.exportDMG()
        }) {
            BuildReadinessSheet(document: document) { itemID, icon in
                editor.assets[itemID] = icon
                editor.exportAfterBuildSheetDismisses = true
            }
        }
        .alert("DMG Studio", isPresented: Binding(
            get: { editor.statusMessage != nil },
            set: { if !$0 { editor.statusMessage = nil } }
        )) {
            Button("OK") { editor.statusMessage = nil }
        } message: {
            Text(editor.statusMessage ?? "")
        }
        .alert("Workspace Web Page Couldn’t Load", isPresented: Binding(
            get: { editor.workspaceWebFailure != nil },
            set: { if !$0 { editor.finishWorkspaceWebFailure() } }
        )) {
            Button("OK", action: editor.finishWorkspaceWebFailure)
        } message: {
            Text(editor.workspaceWebFailure ?? "Check the URL and try again.")
        }
        .frame(minWidth: 1100, minHeight: 700)
        .onAppear {
            editor.prepare(undoManager: undoManager)
        }
        .onChange(of: editor.assets.itemIdentities(in: document)) { previous, _ in
            editor.reconcileAssets(previous: previous)
        }
        .onChange(of: document.sourceAppPath) { _, _ in
            editor.applicationWorkflow.refresh()
        }
        .onChange(of: document.customVolumeIconPath) { _, path in
            editor.assets.restoreVolumeIcon(path: path, document: document)
        }
        .onChange(of: document.configuration) { oldValue, newValue in
            var oldUserValues = oldValue
            var newUserValues = newValue
            oldUserValues.estimatedImageSizeBytes = nil
            newUserValues.estimatedImageSizeBytes = nil
            if oldUserValues != newUserValues {
                document.isEdited = true
            }
        }
        .background(WindowIdentityConfigurator(title: document.projectName, isEdited: document.isEdited))
        .background(EditorKeyMonitor { event in
            if event.keyCode == 53 {
                editor.selection.handleEscape()
                return true
            }
            guard let offset = CanvasNudge.offset(keyCode: event.keyCode, modifierFlags: event.modifierFlags) else {
                return false
            }
            return editor.canvasInteraction.nudgeSelection(by: offset, isRepeat: event.isARepeat)
        })
        .focusedSceneValue(
            \.editorCommandActions,
            EditorCommandActions(
                cut: editor.itemCommands.cutSelected,
                copy: editor.itemCommands.copySelected,
                paste: editor.itemCommands.paste,
                delete: editor.itemCommands.deleteSelected
            )
        )
        .onExitCommand(perform: editor.selection.handleEscape)
    }

    private var sidebar: some View {
        DesignerSidebar(
            panel: $editor.sidebarPanel,
            document: document,
            mutations: editor.mutations,
            selection: editor.selection,
            layerTree: editor.displayedLayerTree,
            resolvedIcons: editor.assets.resolvedIcons,
            collapsedLayerGroupIDs: $editor.collapsedLayerGroupIDs,
            applicationMetadata: editor.applicationWorkflow.metadata,
            applicationDisplayName: editor.applicationWorkflow.displayName,
            volumeIconImage: editor.assets.volumeIconImage,
            applicationIcon: { editor.applicationWorkflow.bundleIcon },
            applicationHasReadableIcon: { editor.applicationWorkflow.hasReadableIcon },
            canPasteItems: { editor.itemCommands.canPaste },
            actions: DesignerSidebarActions(
                cut: editor.itemCommands.cut,
                copy: editor.itemCommands.copy,
                paste: editor.itemCommands.paste,
                duplicate: editor.itemCommands.duplicate,
                delete: editor.itemCommands.deleteContextItems,
                chooseApplicationSource: editor.applicationWorkflow.chooseSource,
                revealApplicationInFinder: editor.applicationWorkflow.revealInFinder,
                chooseOutputLocation: editor.assetWorkflow.chooseOutputLocation,
                chooseVolumeIcon: {
                    editor.assetWorkflow.chooseVolumeIcon(reportError: editor.reportStatus)
                },
                useApplicationVolumeIcon: editor.assetWorkflow.useApplicationVolumeIcon,
                resetVolumeIcon: editor.assetWorkflow.resetVolumeIcon,
                clearSelection: editor.clearSelection
            )
        )
    }

    private var canvasToolPalette: some View {
        CanvasToolPaletteView(
            activeTool: Binding(
                get: { editor.activeCanvasTool },
                set: { editor.activeCanvasTool = $0 }
            ),
            contentOption: $contentToolOption,
            artworkOption: $artworkToolOption,
            shapeOption: $shapeToolOption,
            pathOption: $pathToolOption,
            workspaceControlsPresented: $editor.workspaceArtboardControlsPresented,
            canDelete: editor.canDeleteSelectedItems,
            onClearSelection: editor.clearSelection,
            onActivateArtwork: editor.activateArtworkTool,
            onDelete: editor.itemCommands.deleteSelected
        ) {
            WorkspaceArtboardControls(
                document: document,
                mutations: editor.mutations,
                onChooseImage: editor.assetWorkflow.choosePaintImage
            )
        }
    }

    private var canvasWorkspace: some View {
        DesignerCanvasWorkspace(
            document: document,
            layerTree: editor.displayedLayerTree,
            mutations: editor.mutations,
            selection: editor.selection,
            assets: editor.assets,
            interaction: editor.canvasInteraction,
            webLoading: $editor.workspaceWebLoading,
            onWebFailure: editor.reportWorkspaceWebFailure,
            onCanvasToolTap: editor.handleCanvasToolTap,
            onOpenFinderSettings: { editor.sidebarPanel = .finder }
        ) {
            canvasToolPalette
        }
    }

    private func captureScreenshot(_ target: DesignerScreenshotTarget) {
        DesignerScreenshots(document: document, assets: editor.assets).capture(
            target,
            layerTree: editor.displayedLayerTree,
            reportStatus: editor.reportStatus
        )
    }

    private var inspector: some View {
        DesignerInspector(
            document: document,
            width: inspectorWidth,
            selection: editor.selection,
            mutations: editor.mutations,
            resolvedIcons: editor.assets.resolvedIcons,
            applicationIcon: { editor.applicationWorkflow.bundleIcon },
            applicationHasReadableIcon: { editor.applicationWorkflow.hasReadableIcon },
            onChooseImage: editor.assetWorkflow.choosePaintImage,
            onChooseIcon: { itemID in
                editor.assetWorkflow.chooseIconAsset(for: itemID, reportError: editor.reportStatus)
            },
            onRestoreIcon: editor.assetWorkflow.restoreApplicationIcon,
            onDropIcon: { itemID, url in
                editor.assetWorkflow.applyIconAsset(
                    url,
                    for: itemID,
                    reportError: editor.reportStatus
                )
            },
            reportStatus: editor.reportStatus
        )
    }

    private func saveDesign() {
        _ = projectSession.save()
    }
}
