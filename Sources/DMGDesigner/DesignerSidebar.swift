import AppKit
import SwiftUI

enum SidebarPanel: String, CaseIterable, Identifiable {
    case layers, finder, application, diskImage

    var id: String { rawValue }
    var title: String {
        switch self {
        case .layers: "Layers"
        case .finder: "Finder"
        case .application: "Application"
        case .diskImage: "Disk Image"
        }
    }
    var systemImage: String {
        switch self {
        case .layers: "square.3.layers.3d"
        case .finder: "face.smiling"
        case .application: "app"
        case .diskImage: "externaldrive"
        }
    }
    var help: String { "Show \(title) settings" }
}

/// Commands the sidebar panels request from the editor, which still owns file panels, metadata
/// refresh, item commands and undo coordination for them.
struct DesignerSidebarActions {
    var cut: (CanvasItem) -> Void
    var copy: (CanvasItem) -> Void
    var paste: () -> Void
    var duplicate: (CanvasItem) -> Void
    var delete: (CanvasItem) -> Void
    var chooseApplicationSource: () -> Void
    var revealApplicationInFinder: () -> Void
    var chooseOutputLocation: () -> Void
    var chooseVolumeIcon: () -> Void
    var useApplicationVolumeIcon: () -> Void
    var resetVolumeIcon: () -> Void
    var clearSelection: () -> Void
}

/// Segmented router for the left sidebar.
struct DesignerSidebar: View {
    @Binding var panel: SidebarPanel
    let document: DesignDocument
    let mutations: DocumentMutationCoordinator
    let selection: EditorSelectionState
    let layerTree: LayerTree
    let resolvedIcons: [UUID: NSImage]
    @Binding var collapsedLayerGroupIDs: Set<UUID>
    let applicationMetadata: ApplicationMetadata?
    let applicationDisplayName: String
    let volumeIconImage: NSImage?
    let applicationIcon: () -> NSImage?
    let applicationHasReadableIcon: () -> Bool
    let canPasteItems: () -> Bool
    let actions: DesignerSidebarActions

    var body: some View {
        VStack(spacing: 0) {
            Picker("Navigation", selection: $panel) {
                ForEach(SidebarPanel.allCases) { item in
                    Label(item.title, systemImage: item.systemImage)
                        .labelStyle(.iconOnly)
                        .tag(item)
                        .help(item.help)
                        .accessibilityLabel(item.title)
                        .accessibilityValue(panel == item ? "Selected" : "Not selected")
                        .accessibilityAddTraits(panel == item ? .isSelected : [])
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(12)

            Divider()

            switch panel {
            case .layers:
                LayersPanel(
                    document: document,
                    mutations: mutations,
                    selection: selection,
                    tree: layerTree,
                    resolvedIcons: resolvedIcons,
                    applicationDisplayName: applicationDisplayName,
                    collapsedGroupIDs: $collapsedLayerGroupIDs,
                    canPasteItems: canPasteItems,
                    onCut: actions.cut,
                    onCopy: actions.copy,
                    onPaste: actions.paste,
                    onDuplicate: actions.duplicate,
                    onDelete: actions.delete
                )
            case .finder:
                FinderSettingsPanel(mutations: mutations, onCancelEditing: actions.clearSelection)
            case .application:
                ApplicationSettingsPanel(
                    sourceAppPath: document.sourceAppPath,
                    metadata: applicationMetadata,
                    displayName: applicationDisplayName,
                    applicationIcon: applicationIcon,
                    onChooseApplication: actions.chooseApplicationSource,
                    onRevealApplication: actions.revealApplicationInFinder
                )
            case .diskImage:
                DiskImageSettingsPanel(
                    document: document,
                    mutations: mutations,
                    volumeIconImage: volumeIconImage,
                    applicationIcon: applicationIcon,
                    applicationHasReadableIcon: applicationHasReadableIcon,
                    onCancelEditing: actions.clearSelection,
                    onChooseOutputLocation: actions.chooseOutputLocation,
                    onChooseVolumeIcon: actions.chooseVolumeIcon,
                    onUseApplicationVolumeIcon: actions.useApplicationVolumeIcon,
                    onResetVolumeIcon: actions.resetVolumeIcon
                )
            }
        }
        .background(.bar)
        .onChange(of: panel) { _, destination in
            if destination != .layers { actions.clearSelection() }
        }
    }
}
