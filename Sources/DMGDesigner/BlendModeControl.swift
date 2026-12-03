import SwiftUI

/// One canonical source for blend-mode labels and menu grouping. Layer modes filter this catalog to
/// their supported raw values; paint modes retain the final non-separable group as well.
enum BlendModeCatalog {
    static let rawSections: [[String]] = [
        ["normal"],
        ["darken", "multiply", "colorBurn"],
        ["lighten", "screen", "colorDodge"],
        ["overlay", "softLight", "hardLight"],
        ["difference", "exclusion"],
        ["hue", "saturation", "color", "luminosity"],
    ]

    static func displayName(for rawValue: String) -> String {
        switch rawValue {
        case "normal": "Normal"
        case "darken": "Darken"
        case "multiply": "Multiply"
        case "colorBurn": "Color Burn"
        case "lighten": "Lighten"
        case "screen": "Screen"
        case "colorDodge": "Color Dodge"
        case "overlay": "Overlay"
        case "softLight": "Soft Light"
        case "hardLight": "Hard Light"
        case "difference": "Difference"
        case "exclusion": "Exclusion"
        case "hue": "Hue"
        case "saturation": "Saturation"
        case "color": "Color"
        case "luminosity": "Luminosity"
        default: rawValue
        }
    }

    static func sections<Mode: InspectorBlendModeOption>(for type: Mode.Type) -> [[Mode]] {
        rawSections.compactMap { section in
            let modes = section.compactMap(Mode.init(rawValue:))
            return modes.isEmpty ? nil : modes
        }
    }
}

protocol InspectorBlendModeOption: RawRepresentable, Identifiable, Hashable where RawValue == String {
    static var normal: Self { get }
}

extension LayerBlendMode: InspectorBlendModeOption {}
extension PaintBlendMode: InspectorBlendModeOption {}

/// The only blend-mode entry point used by the inspector. Both layer and paint bindings receive the
/// same droplet icon, selected chrome, grouped menu, help, and accessibility behavior.
struct InspectorBlendModeButton<Mode: InspectorBlendModeOption>: View {
    @Binding var selection: Mode
    @State private var presented = false

    var body: some View {
        Button {
            presented.toggle()
        } label: {
            Image(systemName: selection == .normal ? "drop" : "drop.fill")
                .frame(width: DesignerTokens.controlHeight, height: DesignerTokens.controlHeight)
        }
        .buttonStyle(InspectorHeaderIconButtonStyle(isSelected: selection != .normal || presented))
        .help("Blend mode: \(BlendModeCatalog.displayName(for: selection.rawValue))")
        .accessibilityLabel("Blend mode")
        .accessibilityValue(BlendModeCatalog.displayName(for: selection.rawValue))
        .popover(isPresented: $presented, arrowEdge: .trailing) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(BlendModeCatalog.sections(for: Mode.self).enumerated()), id: \.offset) { sectionIndex, modes in
                    if sectionIndex > 0 { Divider().padding(.vertical, DesignerTokens.spacingXS) }
                    ForEach(modes) { mode in
                        Button {
                            selection = mode
                            presented = false
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: selection == mode ? "checkmark" : "")
                                    .frame(width: 12)
                                Text(BlendModeCatalog.displayName(for: mode.rawValue))
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                    }
                }
            }
            .padding(.vertical, DesignerTokens.spacingS)
            .frame(width: 210)
        }
    }
}

struct InspectorHeaderIconButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
            }
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .opacity(configuration.isPressed ? 0.68 : 1)
    }
}
