import SwiftUI

protocol CanvasToolOption: CaseIterable, Hashable, Identifiable, RawRepresentable where RawValue == String {
    var title: String { get }
    var systemImage: String { get }
}

extension CanvasToolOption {
    var id: String { rawValue }
}

enum ContentToolOption: String, CanvasToolOption {
    case application, applicationsLink, file, folder, symlink

    var title: String {
        switch self {
        case .application: "Application"
        case .applicationsLink: "Applications Link"
        case .file: "File"
        case .folder: "Folder"
        case .symlink: "Symbolic Link"
        }
    }

    var systemImage: String {
        switch self {
        case .application: "app"
        case .applicationsLink: "folder"
        case .file: "doc"
        case .folder: "folder.fill"
        case .symlink: "arrow.trianglehead.branch"
        }
    }
}

enum ArtworkToolOption: String, CanvasToolOption {
    case image, text, symbol

    var title: String {
        switch self {
        case .image: "Image"
        case .text: "Text"
        case .symbol: "SF Symbol"
        }
    }

    var systemImage: String {
        switch self {
        case .image: "photo"
        case .text: "textformat"
        case .symbol: "sparkles"
        }
    }
}

enum ShapeToolOption: String, CanvasToolOption {
    case rectangle, ellipse

    var title: String {
        switch self {
        case .rectangle: "Rectangle"
        case .ellipse: "Ellipse"
        }
    }

    var systemImage: String {
        switch self {
        case .rectangle: "square"
        case .ellipse: "circle"
        }
    }
}

enum PathToolOption: String, CanvasToolOption {
    case line, arrow, arc, elbow, swoosh

    var title: String {
        switch self {
        case .line: "Line"
        case .arrow: "Arrow"
        case .arc: "Arc"
        case .elbow: "Elbow"
        case .swoosh: "Swoosh"
        }
    }

    var systemImage: String {
        switch self {
        case .line: "line.diagonal"
        case .arrow: "arrow.right"
        case .arc: "arrowshape.turn.up.right"
        case .elbow: "arrow.turn.down.right"
        case .swoosh: "arrow.up.right"
        }
    }
}

enum CanvasEditorTool: Equatable {
    case select
    case content(ContentToolOption)
    case artwork(ArtworkToolOption)
    case shape(ShapeToolOption)
    case path(PathToolOption)
}

/// A Figma-style split tool: the main segment activates the current option and only the chevron
/// opens the option menu. The shared chrome intentionally mirrors `CanvasToolbarButtonStyle`.
struct CanvasSplitToolButton<Option: CanvasToolOption>: View {
    @Binding var option: Option
    let isSelected: Bool
    let mainAction: (Option) -> Void
    let optionAction: (Option) -> Void
    var help: String

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 0) {
            Button {
                mainAction(option)
            } label: {
                Image(systemName: option.systemImage)
                    .frame(minWidth: 30, minHeight: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(CanvasToolbarSegmentButtonStyle())
            .help("Select \(option.title)")
            .accessibilityLabel("Select \(option.title) tool")

            Rectangle()
                .fill(Color.primary.opacity(0.28))
                .frame(width: 1, height: 16)
                .accessibilityHidden(true)

            Menu {
                ForEach(Array(Option.allCases)) { candidate in
                    Button {
                        option = candidate
                        optionAction(candidate)
                    } label: {
                        Label(candidate.title, systemImage: candidate.systemImage)
                    }
                }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .frame(width: 20, height: 28)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(help)
            .accessibilityLabel("\(help) options")
        }
        .modifier(
            CanvasToolbarChrome(
                isSelected: isSelected,
                isPressed: false,
                isHovering: isHovering
            )
        )
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityValue(isSelected ? "Selected" : "Available")
    }
}

private struct CanvasToolbarSegmentButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.primary.opacity(0.18) : .clear)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}
