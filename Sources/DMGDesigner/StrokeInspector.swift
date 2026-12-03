import SwiftUI

/// Geometry-aware stroke controls using purpose-built inspector fields rather than native menu
/// chrome. This keeps the paint, Position/Weight, and endpoint grids aligned at sidebar width.
struct StrokeInspector: View {
    @Binding var settings: StrokeSettings
    let geometry: VectorGeometry

    var body: some View {
        VStack(spacing: DesignerTokens.spacingM) {
            FillInspector(
                title: "Stroke",
                stack: $settings.paints,
                capabilities: (geometry.isClosed ? PaintOwner.closedShape : .openPath).capabilities.stroke,
                isEmbedded: true,
                rowBackground: DesignerTokens.inspectorStrokeBandColor
            )

            Divider()

            HStack(alignment: .bottom, spacing: DesignerTokens.inspectorPairSpacing) {
                StrokePositionField(selection: $settings.alignment)
                StrokeWeightField(weight: $settings.weight)
                AdvancedStrokeButton(settings: $settings)
                    .padding(.bottom, DesignerTokens.fieldCaptionSpacing)
            }

            if !geometry.isClosed {
                HStack(alignment: .bottom, spacing: DesignerTokens.inspectorPairSpacing) {
                    StrokeTerminalField(title: "Start point", selection: $settings.startTerminal, isStart: true)
                    StrokeTerminalField(title: "End point", selection: $settings.endTerminal, isStart: false)
                    InspectorActionButton(
                        systemImage: "arrow.left.arrow.right",
                        help: "Swap start and end points"
                    ) {
                        settings = settings.swappingTerminals()
                    }
                    .padding(.bottom, DesignerTokens.fieldCaptionSpacing)
                }
            }
        }
        .inspectorSectionSurface()
    }
}

private struct StrokePositionField: View {
    @Binding var selection: StrokeAlignment
    @State private var presented = false

    var body: some View {
        InspectorPopupField(title: "Position", presented: $presented) {
            Text(selection.displayName)
            Spacer(minLength: 4)
            Image(systemName: "chevron.down")
                .font(.system(size: 8, weight: .semibold))
        } popup: {
            StrokePopupList {
                ForEach(StrokeAlignment.allCases) { alignment in
                    StrokePopupRow(
                        title: alignment.displayName,
                        selected: selection == alignment
                    ) {
                        selection = alignment
                        presented = false
                    }
                }
            }
        }
    }
}

private struct StrokeWeightField: View {
    @Binding var weight: Double
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: DesignerTokens.fieldCaptionSpacing) {
            InspectorFieldCaption("Weight")
            InspectorField(isFocused: focused) {
                StrokeWeightGlyph()
                    .frame(width: DesignerTokens.fieldAccessorySize, height: DesignerTokens.fieldAccessorySize)
                    .foregroundStyle(.secondary)
                    .padding(.leading, DesignerTokens.spacingS)
                    .accessibilityHidden(true)
                InspectorFieldValueSegment(focus: $focused, unit: "px") {
                    TextField("", value: $weight, format: .number.precision(.fractionLength(0...2)))
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(.trailing)
                        .frame(minWidth: DesignerTokens.inspectorCompactTextMinimum)
                        .accessibilityLabel("Stroke weight")
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct StrokeTerminalField: View {
    let title: String
    @Binding var selection: StrokeTerminal
    let isStart: Bool
    @State private var presented = false

    var body: some View {
        InspectorPopupField(title: title, presented: $presented) {
            StrokeTerminalGlyph(terminal: selection, isStart: isStart)
                .frame(minWidth: DesignerTokens.inspectorTerminalGlyphMinimum, maxWidth: .infinity)
                .frame(height: DesignerTokens.fieldAccessorySize)
            Image(systemName: "chevron.down")
                .font(.system(size: 8, weight: .semibold))
        } popup: {
            StrokePopupList {
                ForEach(StrokeTerminal.Section.allCases, id: \.self) { section in
                    Text(section.displayName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.top, section == .caps ? 2 : 8)

                    ForEach(section.terminals) { terminal in
                        Button {
                            selection = terminal
                            presented = false
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: selection == terminal ? "checkmark" : "")
                                    .frame(width: 12)
                                StrokeTerminalGlyph(terminal: terminal, isStart: isStart)
                                    .frame(width: 66, height: 22)
                                Text(terminal.displayName)
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 8)
                        .frame(height: DesignerTokens.controlHeight + DesignerTokens.spacingXS)
                    }
                }
            }
        }
    }
}

private struct AdvancedStrokeButton: View {
    @Binding var settings: StrokeSettings
    @State private var presented = false

    var body: some View {
        Button {
            presented.toggle()
        } label: {
            Image(systemName: "slider.vertical.3")
                .frame(width: DesignerTokens.controlHeight, height: DesignerTokens.controlHeight)
        }
        .buttonStyle(InspectorHeaderIconButtonStyle(isSelected: presented))
        .help("Advanced stroke settings")
        .accessibilityLabel("Advanced stroke settings")
        .popover(isPresented: $presented, arrowEdge: .trailing) {
            Form {
                Section("Advanced Stroke") {
                    Picker("Join", selection: $settings.join) {
                        ForEach(StrokeJoin.allCases) { join in
                            Text(join.displayName).tag(join)
                        }
                    }
                    if settings.join == .miter {
                        PrecisionField(label: "Miter limit", value: $settings.miterLimit, suffix: "×")
                    }
                }
            }
            .formStyle(.grouped)
            .controlSize(.small)
            .frame(width: 260)
        }
    }
}

private struct InspectorPopupField<FieldContent: View, PopupContent: View>: View {
    let title: String
    @Binding var presented: Bool
    @ViewBuilder let fieldContent: FieldContent
    @ViewBuilder let popupContent: PopupContent

    init(
        title: String,
        presented: Binding<Bool>,
        @ViewBuilder fieldContent: () -> FieldContent,
        @ViewBuilder popup: () -> PopupContent
    ) {
        self.title = title
        self._presented = presented
        self.fieldContent = fieldContent()
        self.popupContent = popup()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignerTokens.fieldCaptionSpacing) {
            InspectorFieldCaption(title)
            InspectorField {
                InspectorFieldSegment(action: { presented.toggle() }) {
                    fieldContent
                }
                .padding(.horizontal, DesignerTokens.spacingS)
                .accessibilityLabel(title)
            }
            .popover(isPresented: $presented, arrowEdge: .trailing) {
                popupContent
            }
        }
        .frame(maxWidth: .infinity)
    }
}


private struct StrokePopupList<Content: View>: View {
    @ViewBuilder let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(.vertical, 8)
            .frame(minWidth: 230)
    }
}

private struct StrokePopupRow: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: selected ? "checkmark" : "")
                    .frame(width: 12)
                Text(title)
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .frame(height: DesignerTokens.controlHeight + DesignerTokens.spacingXS)
    }
}

private struct StrokeWeightGlyph: View {
    var body: some View {
        Canvas { context, size in
            let color = Color.secondary
            let widths: [CGFloat] = [1, 2, 4]
            for (index, width) in widths.enumerated() {
                let y = size.height * (0.25 + CGFloat(index) * 0.25)
                var path = Path()
                path.move(to: CGPoint(x: 2, y: y))
                path.addLine(to: CGPoint(x: size.width - 2, y: y))
                context.stroke(path, with: .color(color), lineWidth: width)
            }
        }
    }
}

/// Picker and field glyph for a stroke terminal.
///
/// Caps and markers are drawn as different things because they ARE different things. A cap shapes
/// the end of the stroke itself, so it is shown as the outline of a thick stroke's end with a
/// dashed centerline stopping at the geometric endpoint: None ends flush with it, Square extends
/// half the weight past it, Round ends in a semicircle past it. A marker is extra geometry at the
/// endpoint, so it is drawn on a thin shaft.
///
/// Everything is drawn for the START end (terminal on the left, pointing outward to the left) and
/// mirrored for the end point, and the endpoint is inset by the largest thing that can extend past
/// it -- a marker centered on the endpoint must not be cropped by the glyph's own frame.
private struct StrokeTerminalGlyph: View {
    let terminal: StrokeTerminal
    let isStart: Bool

    /// Outline thickness of the cap glyphs' "thick stroke".
    private static let capThickness: CGFloat = 10
    /// Room left of the endpoint: covers the widest overhang (round/square cap: half the
    /// thickness; triangle tip: 6; circle/diamond radius: 5) plus the outline's half-width.
    private static let inset: CGFloat = 8

    var body: some View {
        Canvas { context, size in
            if !isStart {
                context.translateBy(x: size.width, y: 0)
                context.scaleBy(x: -1, y: 1)
            }
            let end = CGPoint(x: Self.inset, y: size.height / 2)
            let far = size.width - 3
            switch terminal.section {
            case .caps:
                drawCap(terminal, at: end, far: far, context: &context)
            case .markers:
                drawMarker(terminal, at: end, far: far, context: &context)
            }
        }
    }

    private func drawCap(_ terminal: StrokeTerminal, at end: CGPoint, far: CGFloat, context: inout GraphicsContext) {
        let half = Self.capThickness / 2
        let top = end.y - half
        let bottom = end.y + half
        var outline = Path()
        outline.move(to: CGPoint(x: far, y: top))
        switch terminal {
        case .round:
            outline.addLine(to: CGPoint(x: end.x, y: top))
            outline.addArc(center: end, radius: half, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: true)
        case .square:
            outline.addLine(to: CGPoint(x: end.x - half, y: top))
            outline.addLine(to: CGPoint(x: end.x - half, y: bottom))
        default: // .none: butt end, flush with the endpoint
            outline.addLine(to: CGPoint(x: end.x, y: top))
            outline.addLine(to: CGPoint(x: end.x, y: bottom))
        }
        outline.addLine(to: CGPoint(x: far, y: bottom))
        context.stroke(outline, with: .color(.primary), style: StrokeStyle(lineWidth: 1, lineJoin: .round))

        var centerline = Path()
        centerline.move(to: end)
        centerline.addLine(to: CGPoint(x: far, y: end.y))
        context.stroke(centerline, with: .color(.secondary), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
    }

    private func drawMarker(_ terminal: StrokeTerminal, at end: CGPoint, far: CGFloat, context: inout GraphicsContext) {
        let line = StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
        // The shaft starts where the marker's body ends, so outlined markers stay hollow.
        let shaftStart: CGFloat
        var marker = Path()
        switch terminal {
        case .lineArrow:
            marker.move(to: CGPoint(x: end.x + 6, y: end.y - 4.5))
            marker.addLine(to: end)
            marker.addLine(to: CGPoint(x: end.x + 6, y: end.y + 4.5))
            shaftStart = end.x
        case .triangle:
            // Points outward: tip at the endpoint's outer side.
            marker.move(to: CGPoint(x: end.x - 5, y: end.y))
            marker.addLine(to: CGPoint(x: end.x + 5, y: end.y - 5))
            marker.addLine(to: CGPoint(x: end.x + 5, y: end.y + 5))
            marker.closeSubpath()
            shaftStart = end.x + 5
        case .reversedTriangle:
            marker.move(to: CGPoint(x: end.x + 5, y: end.y))
            marker.addLine(to: CGPoint(x: end.x - 5, y: end.y - 5))
            marker.addLine(to: CGPoint(x: end.x - 5, y: end.y + 5))
            marker.closeSubpath()
            shaftStart = end.x + 5
        case .circle:
            marker.addEllipse(in: CGRect(x: end.x - 4.5, y: end.y - 4.5, width: 9, height: 9))
            shaftStart = end.x + 4.5
        case .diamond:
            marker.move(to: CGPoint(x: end.x - 5, y: end.y))
            marker.addLine(to: CGPoint(x: end.x, y: end.y - 5))
            marker.addLine(to: CGPoint(x: end.x + 5, y: end.y))
            marker.addLine(to: CGPoint(x: end.x, y: end.y + 5))
            marker.closeSubpath()
            shaftStart = end.x + 5
        default:
            shaftStart = end.x
        }
        var shaft = Path()
        shaft.move(to: CGPoint(x: shaftStart, y: end.y))
        shaft.addLine(to: CGPoint(x: far, y: end.y))
        context.stroke(shaft, with: .color(.primary), style: line)
        context.stroke(marker, with: .color(.primary), style: line)
    }
}
