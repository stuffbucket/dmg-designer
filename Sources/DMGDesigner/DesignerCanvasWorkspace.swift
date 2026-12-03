import AppKit
import SwiftUI

/// Interactive center canvas: workspace artboard, Finder preview, loading state and editor chrome.
struct DesignerCanvasWorkspace<ToolPalette: View>: View {
    let document: DesignDocument
    let layerTree: LayerTree
    let mutations: DocumentMutationCoordinator
    let selection: EditorSelectionState
    let assets: DesignerAssetStore
    let interaction: CanvasInteractionController
    @Binding var webLoading: Bool
    let onWebFailure: (Error) -> Void
    let onCanvasToolTap: (CGPoint) -> Void
    let onOpenFinderSettings: () -> Void
    @ViewBuilder let toolPalette: () -> ToolPalette

    @State private var sizeStatusHovered = false

    var body: some View {
        GeometryReader { proxy in
            let availableWidth = max(300, proxy.size.width - 80)
            let availableHeight = max(300, proxy.size.height - 110)
            let scale = min(
                1.18,
                min(
                    availableWidth / document.canvasWidth,
                    availableHeight / (document.canvasHeight + 34)
                )
            )

            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture(perform: selection.clear)

                WorkspaceArtboardView(
                    fills: document.workspaceArtboardFills,
                    appearance: document.workspaceArtboardAppearance,
                    onWebLoadingChange: { webLoading = $0 },
                    onWebFailure: onWebFailure
                )
                if document.workspaceGridVisible {
                    WorkspaceGridOverlay(appearance: document.workspaceArtboardAppearance)
                }
                FinderWindowPreview(
                    style: document.style,
                    accentHex: document.accentHex,
                    volumeName: document.volumeName,
                    canvasWidth: document.canvasWidth,
                    canvasHeight: document.canvasHeight,
                    items: document.items,
                    layerTree: layerTree,
                    iconSize: document.iconSize,
                    textSize: document.textSize,
                    showInstruction: document.showInstruction,
                    finderBackgroundVisible: document.finderBackgroundVisible,
                    finderBackgroundOpacity: document.finderBackgroundOpacity,
                    finderBackgroundFills: document.finderBackgroundFills,
                    selectedItemIDs: document.selectedItemIDs,
                    resizeHandleItemID: selection.resizeHandleItemID,
                    editingTextItemID: selection.editingTextItemID,
                    editingTextDraft: selection.editingTextDraft,
                    onBeginTextEditing: selection.beginTextEditing,
                    onUpdateTextDraft: selection.updateTextDraft,
                    onFinishTextEditing: selection.finishTextEditing,
                    finderPreviewAppearance: document.finderPreviewAppearance,
                    iconProvider: { item in assets[item.id] },
                    labelBackgroundProvider: { item in backgroundResolver.effectiveHex(for: item) },
                    itemGesture: { item in interaction.dragGesture(for: item, scale: scale) },
                    resizeGesture: { item, handle in
                        interaction.resizeGesture(for: item, handle: handle, scale: scale)
                    },
                    onSelectBackground: selection.clear,
                    onCanvasTap: onCanvasToolTap,
                    onVolumeNameChange: { name in
                        mutations.perform("Rename Volume") {
                            document.volumeName = name
                        }
                    },
                    onCancelEditing: selection.clear,
                    onSelect: { id in
                        selection.selectCanvasItem(
                            id,
                            extending: NSEvent.modifierFlags.contains(.command)
                                || NSEvent.modifierFlags.contains(.shift)
                        )
                    },
                    usesTextPlacementCursor: selection.activeTool == .artwork(.text)
                )
                .scaleEffect(scale)

                if webLoading {
                    VStack {
                        HStack {
                            Spacer()
                            ProgressView()
                                .controlSize(.small)
                                .padding(8)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                                .accessibilityLabel("Loading workspace web page")
                        }
                        Spacer()
                    }
                    .padding(16)
                    .allowsHitTesting(false)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .overlay(alignment: .top) {
                toolPalette()
                    .padding(.top, 14)
            }
            .overlay(alignment: .bottom) {
                sizeStatus
                    .padding(.bottom, 14)
            }
        }
    }

    private var backgroundResolver: FinderBackgroundResolver {
        FinderBackgroundResolver(
            document: document,
            sampleImage: { asset, item in
                assets.sampledHex(asset: asset, at: item, document: document)
            }
        )
    }

    private var sizeStatus: some View {
        Button {
            selection.clear()
            onOpenFinderSettings()
        } label: {
            HStack(spacing: 10) {
                Label(
                    "\(Int(document.canvasWidth)) × \(Int(document.canvasHeight)) px",
                    systemImage: "rectangle.dashed"
                )
                Rectangle()
                    .fill(Color.primary)
                    .frame(width: 1, height: 12)
                    .accessibilityHidden(true)
                Label("Retina 2×", systemImage: "sparkles")
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(.regularMaterial, in: Capsule())
            .overlay {
                Capsule()
                    .stroke(Color.primary, lineWidth: sizeStatusHovered ? 1.5 : 1)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { sizeStatusHovered = $0 }
        .pointingHandOnHover()
        .help("Open Finder settings to edit window width and height")
        .accessibilityLabel(
            "Finder window size, \(Int(document.canvasWidth)) by \(Int(document.canvasHeight)) pixels, Retina two times"
        )
        .accessibilityHint("Opens the editable Finder width and height controls")
        .zIndex(20)
    }
}
