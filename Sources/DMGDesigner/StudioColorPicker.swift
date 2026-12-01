import AppKit
import SwiftUI

/// A compact inspector color control backed by a six-digit RGB hex string.
///
/// Pass an opacity binding to expose an alpha slider in the popover. Opacity is
/// intentionally stored separately so `hex` always remains an `RRGGBB` value.
public struct StudioColorPicker: View {
    @Binding private var hex: String

    private let title: String
    private let opacity: Binding<Double>?
    private let swatches: [String]
    private let inline: Bool

    @State private var isPresented = false
    @State private var hue: Double
    @State private var saturation: Double
    @State private var value: Double
    @State private var hexDraft: String
    @FocusState private var isHexFieldFocused: Bool

    public static let defaultSwatches = [
        "FFFFFF", "D9D9DE", "85858F", "26262B",
        "FF5A5F", "FF9F43", "FFD43B", "52C97A",
        "2EC4B6", "42A5F5", "4E7BFB", "8A5CFF"
    ]

    /// Creates a color picker suitable for a compact inspector.
    ///
    /// - Parameters:
    ///   - title: The label shown in the inspector row.
    ///   - hex: A binding containing a six-digit RGB value, with or without `#`.
    ///   - opacity: Optional normalized alpha binding. When omitted, the opacity
    ///     control is hidden and the selected color is treated as fully opaque.
    ///   - swatches: Reusable six-digit RGB presets shown in the popover.
    public init(
        _ title: String,
        hex: Binding<String>,
        opacity: Binding<Double>? = nil,
        swatches: [String] = StudioColorPicker.defaultSwatches,
        inline: Bool = false
    ) {
        self.title = title
        self._hex = hex
        self.opacity = opacity
        self.swatches = swatches.compactMap(Self.normalizedHex)
        self.inline = inline

        let normalized = Self.normalizedHex(hex.wrappedValue) ?? "000000"
        let components = Self.hsvComponents(for: normalized)
        self._hue = State(initialValue: components.hue)
        self._saturation = State(initialValue: components.saturation)
        self._value = State(initialValue: components.value)
        self._hexDraft = State(initialValue: normalized)
    }

    @ViewBuilder
    public var body: some View {
        if inline {
            pickerPanel
                .onChange(of: hex) { _, newValue in
                    synchronize(with: newValue)
                }
        } else {
            LabeledContent {
                Button {
                    isPresented.toggle()
                } label: {
                    HStack(spacing: DesignerTokens.spacingXS) {
                        StudioColorWell(color: selectedColor, opacity: resolvedOpacity)
                            .frame(width: 18, height: 16)

                        Text("#\(displayHex)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 7, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 5)
                    .frame(height: DesignerTokens.controlHeight)
                    .contentShape(Rectangle())
                    .background(
                        Color(nsColor: .controlBackgroundColor),
                        in: RoundedRectangle(cornerRadius: DesignerTokens.cornerRadius - 3)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: DesignerTokens.cornerRadius - 3)
                            .stroke(.separator.opacity(0.75), lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
                .popover(isPresented: $isPresented, arrowEdge: .trailing) {
                    pickerPanel
                }
                .accessibilityLabel(title)
                .accessibilityValue("#\(displayHex)")
            } label: {
                Text(title)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .frame(minHeight: DesignerTokens.controlHeight)
            .onChange(of: hex) { _, newValue in
                synchronize(with: newValue)
            }
        }
    }

    private var pickerPanel: some View {
        VStack(alignment: .leading, spacing: DesignerTokens.spacingM) {
            StudioSaturationValuePlane(
                hue: hue,
                saturation: $saturation,
                value: $value,
                onChange: updateHexFromHSV
            )
            .frame(height: inline ? 220 : 142)

            StudioChannelSlider(
                value: $hue,
                background: AnyShapeStyle(StudioColorPicker.hueGradient),
                onChange: updateHexFromHSV,
                accessibilityLabel: "Hue"
            )

            if let opacity {
                StudioChannelSlider(
                    value: opacity,
                    background: AnyShapeStyle(
                        LinearGradient(
                            colors: [selectedColor.opacity(0), selectedColor],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    ),
                    showsCheckerboard: true,
                    onChange: {},
                    accessibilityLabel: "Opacity"
                )
            }

            hexEditor

            if !swatches.isEmpty {
                swatchGrid
            }
        }
        .padding(DesignerTokens.inspectorPadding)
        .frame(width: inline ? 330 : 238)
        .onAppear {
            synchronize(with: hex)
        }
        .onDisappear {
            commitHexDraft()
        }
    }

    private var hexEditor: some View {
        HStack(spacing: DesignerTokens.spacingS) {
            Text("HEX")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 3) {
                Text("#")
                    .foregroundStyle(.tertiary)

                TextField("RRGGBB", text: $hexDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, design: .monospaced))
                    .focused($isHexFieldFocused)
                    .onChange(of: hexDraft) { _, newValue in
                        let cleaned = Self.hexCharacters(in: newValue)
                        if cleaned != newValue {
                            hexDraft = cleaned
                        }
                    }
                    .onSubmit(commitHexDraft)
                    .onChange(of: isHexFieldFocused) { wasFocused, isFocused in
                        if wasFocused && !isFocused {
                            commitHexDraft()
                        }
                    }
            }
            .padding(.horizontal, DesignerTokens.spacingS)
            .frame(maxWidth: .infinity, minHeight: DesignerTokens.controlHeight - 2)
            .background(.quaternary.opacity(0.28), in: RoundedRectangle(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .stroke(isHexFieldFocused ? Color.accentColor : Color(nsColor: .separatorColor).opacity(0.7), lineWidth: 1)
            }
        }
    }

    private var swatchGrid: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: DesignerTokens.spacingXS), count: 6),
            spacing: DesignerTokens.spacingXS
        ) {
            ForEach(swatches, id: \.self) { swatch in
                Button {
                    apply(hex: swatch)
                } label: {
                    StudioColorWell(color: Self.color(for: swatch), opacity: 1)
                        .frame(height: 22)
                        .overlay {
                            RoundedRectangle(cornerRadius: 5)
                                .stroke(
                                    displayHex == swatch ? Color.accentColor : Color(nsColor: .separatorColor).opacity(0.55),
                                    lineWidth: displayHex == swatch ? 2 : 1
                                )
                        }
                }
                .buttonStyle(.plain)
                .help("#\(swatch)")
                .accessibilityLabel("Color #\(swatch)")
            }
        }
    }

    private var selectedColor: Color {
        Color(hue: hue, saturation: saturation, brightness: value)
    }

    private var resolvedOpacity: Double {
        min(max(opacity?.wrappedValue ?? 1, 0), 1)
    }

    private var displayHex: String {
        Self.normalizedHex(hex) ?? Self.rgbHex(hue: hue, saturation: saturation, value: value)
    }

    private func updateHexFromHSV() {
        let updated = Self.rgbHex(hue: hue, saturation: saturation, value: value)
        hexDraft = updated
        hex = updated
    }

    private func apply(hex newHex: String) {
        let components = Self.hsvComponents(for: newHex)
        hue = components.hue
        saturation = components.saturation
        value = components.value
        hexDraft = newHex
        hex = newHex
    }

    private func commitHexDraft() {
        guard let normalized = Self.normalizedHex(hexDraft) else {
            hexDraft = displayHex
            return
        }
        apply(hex: normalized)
    }

    private func synchronize(with newHex: String) {
        guard let normalized = Self.normalizedHex(newHex) else { return }
        let currentHSVHex = Self.rgbHex(hue: hue, saturation: saturation, value: value)
        guard normalized != currentHSVHex else {
            if !isHexFieldFocused { hexDraft = normalized }
            return
        }

        let components = Self.hsvComponents(for: normalized)
        hue = components.hue
        saturation = components.saturation
        value = components.value
        if !isHexFieldFocused { hexDraft = normalized }
    }

    private static let hueGradient = LinearGradient(
        stops: stride(from: 0.0, through: 1.0, by: 1.0 / 12.0).map {
            Gradient.Stop(color: Color(hue: $0, saturation: 1, brightness: 1), location: $0)
        },
        startPoint: .leading,
        endPoint: .trailing
    )

    private static func normalizedHex(_ input: String) -> String? {
        let cleaned = hexCharacters(in: input)
        guard cleaned.count == 6 else { return nil }
        return cleaned
    }

    private static func hexCharacters(in input: String) -> String {
        String(input.uppercased().filter { $0.isHexDigit }.prefix(6))
    }

    private static func color(for hex: String) -> Color {
        let components = rgbComponents(for: hex)
        return Color(
            .sRGB,
            red: components.red,
            green: components.green,
            blue: components.blue,
            opacity: 1
        )
    }

    private static func rgbComponents(for hex: String) -> (red: Double, green: Double, blue: Double) {
        let normalized = normalizedHex(hex) ?? "000000"
        let value = UInt64(normalized, radix: 16) ?? 0
        return (
            Double((value >> 16) & 0xFF) / 255,
            Double((value >> 8) & 0xFF) / 255,
            Double(value & 0xFF) / 255
        )
    }

    private static func hsvComponents(for hex: String) -> (hue: Double, saturation: Double, value: Double) {
        let rgb = rgbComponents(for: hex)
        let color = NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 0
        color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return (Double(hue), Double(saturation), Double(brightness))
    }

    private static func rgbHex(hue: Double, saturation: Double, value: Double) -> String {
        let color = NSColor(
            calibratedHue: CGFloat(hue),
            saturation: CGFloat(saturation),
            brightness: CGFloat(value),
            alpha: 1
        ).usingColorSpace(.sRGB) ?? .black
        return String(
            format: "%02X%02X%02X",
            Int(round(color.redComponent * 255)),
            Int(round(color.greenComponent * 255)),
            Int(round(color.blueComponent * 255))
        )
    }
}

private struct StudioSaturationValuePlane: View {
    let hue: Double
    @Binding var saturation: Double
    @Binding var value: Double
    let onChange: () -> Void

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                Color(hue: hue, saturation: 1, brightness: 1)
                LinearGradient(colors: [.white, .white.opacity(0)], startPoint: .leading, endPoint: .trailing)
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)

                Circle()
                    .fill(Color(hue: hue, saturation: saturation, brightness: value))
                    .frame(width: 12, height: 12)
                    .overlay(Circle().stroke(.white, lineWidth: 2))
                    .shadow(color: .black.opacity(0.42), radius: 1.5)
                    .position(
                        x: min(max(saturation * proxy.size.width, 6), proxy.size.width - 6),
                        y: min(max((1 - value) * proxy.size.height, 6), proxy.size.height - 6)
                    )
                    .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: DesignerTokens.cornerRadius - 2))
            .overlay {
                RoundedRectangle(cornerRadius: DesignerTokens.cornerRadius - 2)
                    .stroke(.black.opacity(0.16), lineWidth: 1)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        saturation = min(max(gesture.location.x / max(proxy.size.width, 1), 0), 1)
                        value = 1 - min(max(gesture.location.y / max(proxy.size.height, 1), 0), 1)
                        onChange()
                    }
            )
        }
        .accessibilityElement()
        .accessibilityLabel("Saturation and brightness")
        .accessibilityValue("Saturation \(Int(saturation * 100)) percent, brightness \(Int(value * 100)) percent")
    }
}

private struct StudioChannelSlider: View {
    @Binding var value: Double
    let background: AnyShapeStyle
    var showsCheckerboard = false
    let onChange: () -> Void
    let accessibilityLabel: String

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                if showsCheckerboard {
                    StudioCheckerboard(squareSize: 5)
                }

                Capsule().fill(background)

                Circle()
                    .fill(.white)
                    .frame(width: 14, height: 14)
                    .overlay(Circle().stroke(.black.opacity(0.28), lineWidth: 1))
                    .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
                    .position(
                        x: min(max(value * proxy.size.width, 7), proxy.size.width - 7),
                        y: proxy.size.height / 2
                    )
                    .allowsHitTesting(false)
            }
            .clipShape(Capsule())
            .overlay(Capsule().stroke(.black.opacity(0.14), lineWidth: 1))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        value = min(max(gesture.location.x / max(proxy.size.width, 1), 0), 1)
                        onChange()
                    }
            )
        }
        .frame(height: 16)
        .accessibilityElement()
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue("\(Int(value * 100)) percent")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                value = min(value + 0.01, 1)
            case .decrement:
                value = max(value - 0.01, 0)
            @unknown default:
                break
            }
            onChange()
        }
    }
}

private struct StudioColorWell: View {
    let color: Color
    let opacity: Double

    var body: some View {
        ZStack {
            StudioCheckerboard(squareSize: 4)
            color.opacity(opacity)
        }
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay {
            RoundedRectangle(cornerRadius: 5)
                .stroke(.black.opacity(0.16), lineWidth: 1)
        }
    }
}

private struct StudioCheckerboard: View {
    let squareSize: CGFloat

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
            let columns = Int(ceil(size.width / squareSize))
            let rows = Int(ceil(size.height / squareSize))
            for row in 0..<rows {
                for column in 0..<columns where (row + column).isMultiple(of: 2) {
                    let rect = CGRect(
                        x: CGFloat(column) * squareSize,
                        y: CGFloat(row) * squareSize,
                        width: squareSize,
                        height: squareSize
                    )
                    context.fill(Path(rect), with: .color(Color(nsColor: .lightGray).opacity(0.55)))
                }
            }
        }
    }
}
