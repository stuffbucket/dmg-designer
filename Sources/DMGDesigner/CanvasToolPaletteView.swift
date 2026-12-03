import SwiftUI

/// Floating Figma-style canvas tools. Main buttons activate the current option; chevrons choose it.
struct CanvasToolPaletteView<WorkspaceControls: View>: View {
    @Binding var activeTool: CanvasEditorTool
    @Binding var contentOption: ContentToolOption
    @Binding var artworkOption: ArtworkToolOption
    @Binding var shapeOption: ShapeToolOption
    @Binding var pathOption: PathToolOption
    @Binding var workspaceControlsPresented: Bool

    let canDelete: Bool
    let onClearSelection: () -> Void
    let onActivateArtwork: (ArtworkToolOption) -> Void
    let onDelete: () -> Void
    @ViewBuilder let workspaceControls: () -> WorkspaceControls

    var body: some View {
        HStack(spacing: 4) {
            Button {
                activeTool = .select
                onClearSelection()
            } label: {
                Image(systemName: "cursorarrow")
            }
            .buttonStyle(CanvasToolbarButtonStyle(isSelected: activeTool == .select))
            .help("Select and clear the current selection")
            .accessibilityLabel("Select tool")

            separator

            CanvasSplitToolButton(
                option: $contentOption,
                isSelected: isContentToolActive,
                mainAction: { activeTool = .content($0) },
                optionAction: { activeTool = .content($0) },
                help: "Finder content"
            )

            CanvasSplitToolButton(
                option: $artworkOption,
                isSelected: isArtworkToolActive,
                mainAction: onActivateArtwork,
                optionAction: onActivateArtwork,
                help: "Artwork"
            )

            CanvasSplitToolButton(
                option: $shapeOption,
                isSelected: isShapeToolActive,
                mainAction: { activeTool = .shape($0) },
                optionAction: { activeTool = .shape($0) },
                help: "Shape"
            )

            CanvasSplitToolButton(
                option: $pathOption,
                isSelected: isPathToolActive,
                mainAction: { activeTool = .path($0) },
                optionAction: { activeTool = .path($0) },
                help: "Path and stroke"
            )

            separator

            Button {
                workspaceControlsPresented.toggle()
            } label: {
                Image(systemName: "rectangle.fill.on.rectangle.fill")
            }
            .buttonStyle(CanvasToolbarButtonStyle(isSelected: workspaceControlsPresented))
            .help("Edit the workspace artboard; it is not included in the DMG")
            .accessibilityLabel("Workspace artboard settings")
            .popover(isPresented: $workspaceControlsPresented, arrowEdge: .top) {
                workspaceControls()
            }

            separator

            Button {
                if canDelete { onDelete() }
            } label: {
                Image(systemName: canDelete ? "trash" : "trash.slash")
            }
            .buttonStyle(CanvasToolbarButtonStyle())
            .help(canDelete ? "Delete selected items" : "Select a removable item to delete")
            .accessibilityLabel("Delete selected items")
            .disabled(!canDelete)
        }
        .controlSize(.large)
        .padding(6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(Color.primary, lineWidth: 1)
        }
        .shadow(color: Color(nsColor: .shadowColor).opacity(0.34), radius: 12, y: 5)
        .pointingHandOnHover()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Canvas tools")
    }

    private var isContentToolActive: Bool {
        if case .content = activeTool { return true }
        return false
    }

    private var isArtworkToolActive: Bool {
        if case .artwork = activeTool { return true }
        return false
    }

    private var isShapeToolActive: Bool {
        if case .shape = activeTool { return true }
        return false
    }

    private var isPathToolActive: Bool {
        if case .path = activeTool { return true }
        return false
    }

    private var separator: some View {
        Rectangle()
            .fill(Color.primary)
            .frame(width: 1, height: 22)
            .accessibilityHidden(true)
    }
}
