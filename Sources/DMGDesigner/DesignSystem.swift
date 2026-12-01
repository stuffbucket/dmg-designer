import AppKit
import SwiftUI

/// Pure sRGB/WCAG contrast calculations used by previews and custom controls.
enum AccessibleContrast {
    static let minimumRatio = 4.0
    static let darkForegroundHex = "111318"
    static let lightForegroundHex = "FFFFFF"

    struct RGB: Equatable, Sendable {
        let red: Double
        let green: Double
        let blue: Double

        init?(hex: String) {
            let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
            guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else { return nil }
            red = Double(value >> 16) / 255
            green = Double((value >> 8) & 0xFF) / 255
            blue = Double(value & 0xFF) / 255
        }

        var hex: String {
            String(
                format: "%02X%02X%02X",
                Int((red.clamped * 255).rounded()),
                Int((green.clamped * 255).rounded()),
                Int((blue.clamped * 255).rounded())
            )
        }

        var relativeLuminance: Double {
            func linear(_ component: Double) -> Double {
                component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        }

        func blended(over background: RGB, alpha: Double) -> RGB {
            let amount = alpha.clamped
            return RGB(
                red: red * amount + background.red * (1 - amount),
                green: green * amount + background.green * (1 - amount),
                blue: blue * amount + background.blue * (1 - amount)
            )
        }

        func interpolated(to other: RGB, amount: Double) -> RGB {
            let amount = amount.clamped
            return RGB(
                red: red + (other.red - red) * amount,
                green: green + (other.green - green) * amount,
                blue: blue + (other.blue - blue) * amount
            )
        }

        private init(red: Double, green: Double, blue: Double) {
            self.red = red
            self.green = green
            self.blue = blue
        }
    }

    static func contrastRatio(foregroundHex: String, backgroundHex: String) -> Double {
        guard let foreground = RGB(hex: foregroundHex), let background = RGB(hex: backgroundHex) else { return 1 }
        let lighter = max(foreground.relativeLuminance, background.relativeLuminance)
        let darker = min(foreground.relativeLuminance, background.relativeLuminance)
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// Keeps a preferred color when it passes; otherwise chooses whichever near-black/white candidate
    /// has the stronger WCAG contrast against the effective background.
    static func foregroundHex(
        backgroundHex: String,
        preferredHex: String? = nil,
        minimumRatio: Double = minimumRatio
    ) -> String {
        if let preferredHex, contrastRatio(foregroundHex: preferredHex, backgroundHex: backgroundHex) >= minimumRatio {
            return preferredHex
        }
        let darkRatio = contrastRatio(foregroundHex: darkForegroundHex, backgroundHex: backgroundHex)
        let lightRatio = contrastRatio(foregroundHex: lightForegroundHex, backgroundHex: backgroundHex)
        return darkRatio >= lightRatio ? darkForegroundHex : lightForegroundHex
    }

    static func blendedHex(foregroundHex: String, over backgroundHex: String, alpha: Double) -> String {
        guard let foreground = RGB(hex: foregroundHex), let background = RGB(hex: backgroundHex) else {
            return backgroundHex
        }
        return foreground.blended(over: background, alpha: alpha).hex
    }

    static func interpolatedHex(colors: [String], amount: Double) -> String {
        let values = colors.compactMap(RGB.init(hex:))
        guard let first = values.first else { return "808080" }
        guard values.count > 1 else { return first.hex }
        let scaled = amount.clamped * Double(values.count - 1)
        let lower = min(Int(scaled), values.count - 2)
        return values[lower].interpolated(to: values[lower + 1], amount: scaled - Double(lower)).hex
    }
}

/// Estimates the color immediately under generated Finder content. Image callers can override this
/// with a sampled pixel; web content falls back to the configured Finder color.
enum FinderBackgroundContrast {
    static func approximateHex(
        source: FinderBackgroundSource,
        style: BackgroundStyle,
        colorHex: String,
        gradientID: String,
        x: Double,
        y: Double,
        width: Double,
        height: Double
    ) -> String {
        let horizontal = (x / max(width, 1)).clamped
        let vertical = (y / max(height, 1)).clamped
        let amount = ((horizontal + vertical) / 2).clamped

        switch source {
        case .color:
            return colorHex
        case .gradient:
            return AccessibleContrast.interpolatedHex(colors: ArtboardGradient.preset(id: gradientID).colors, amount: amount)
        case .image, .desktop, .web:
            return colorHex
        case .template:
            switch style {
            case .blueprint: return horizontal < 0.36 ? "4E7BFB" : "F2F2ED"
            case .glass:
                return AccessibleContrast.interpolatedHex(colors: ["143061", "2E89BD", "87D1E3"], amount: amount)
            case .aurora:
                return AccessibleContrast.interpolatedHex(colors: ["140838", "2E1261", "084057"], amount: amount)
            case .editorial: return "F2E8D4"
            case .minimal: return AccessibleContrast.interpolatedHex(colors: ["FFFFFF", "F0F2F7"], amount: vertical)
            }
        }
    }
}

private extension Double {
    var clamped: Double { min(1, max(0, self)) }
}

extension NSImage {
    /// Samples an image for local contrast decisions. Coordinates are normalized from the preview's
    /// top-leading corner; failure safely leaves the generated-background fallback in control.
    func sampledHex(normalizedX: Double, normalizedY: Double) -> String? {
        guard let data = tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: data),
              bitmap.pixelsWide > 0,
              bitmap.pixelsHigh > 0 else { return nil }
        let x = min(bitmap.pixelsWide - 1, max(0, Int(normalizedX.clamped * Double(bitmap.pixelsWide - 1))))
        let y = min(bitmap.pixelsHigh - 1, max(0, Int((1 - normalizedY.clamped) * Double(bitmap.pixelsHigh - 1))))
        guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return nil }
        return String(
            format: "%02X%02X%02X",
            Int((color.redComponent * 255).rounded()),
            Int((color.greenComponent * 255).rounded()),
            Int((color.blueComponent * 255).rounded())
        )
    }
}

enum DesignerTokens {
    static let spacingXS: CGFloat = 4
    static let spacingS: CGFloat = 8
    static let spacingM: CGFloat = 12
    static let spacingL: CGFloat = 16
    static let cornerRadius: CGFloat = 8
    static let controlHeight: CGFloat = 24
    static let inspectorPadding: CGFloat = 12
    static let numericFieldWidth: CGFloat = 42
}

enum InspectorSectionPresentation {
    case form
    case card
}

private struct InspectorSectionPresentationKey: EnvironmentKey {
    static let defaultValue: InspectorSectionPresentation = .form
}

extension EnvironmentValues {
    var inspectorSectionPresentation: InspectorSectionPresentation {
        get { self[InspectorSectionPresentationKey.self] }
        set { self[InspectorSectionPresentationKey.self] = newValue }
    }
}

/// A native `Section` in settings sidebars and a purpose-built card in the selection inspector.
/// The card path deliberately avoids `Form`: macOS Form rewrites text-field baselines and causes
/// compound value/unit controls to split vertically even when their explicit constraints are valid.
struct InspectorSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @Environment(\.inspectorSectionPresentation) private var presentation

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    @ViewBuilder
    var body: some View {
        switch presentation {
        case .form:
            Section {
                content
            } header: {
                Text(title)
            }
        case .card:
            VStack(alignment: .leading, spacing: DesignerTokens.spacingM) {
                Text(title)
                    .font(.headline)
                content
            }
            .inspectorCardChrome()
        }
    }
}

extension View {
    func inspectorCardChrome() -> some View {
        padding(DesignerTokens.inspectorPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Color(nsColor: .controlBackgroundColor).opacity(0.72),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
    }
}

/// A deterministic switch for form-free inspector cards. Native macOS switch styling can lose its
/// thumb when hosted in custom inspector hierarchies, so the track and thumb are drawn explicitly.
struct InspectorSwitch: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: DesignerTokens.spacingL) {
            Text(title)
            Button {
                withAnimation(.easeOut(duration: 0.14)) {
                    isOn.toggle()
                }
            } label: {
                Capsule(style: .continuous)
                    .fill(isOn ? Color.accentColor : Color.secondary.opacity(0.30))
                    .frame(width: 46, height: 24)
                    .overlay(alignment: isOn ? .trailing : .leading) {
                        Circle()
                            .fill(Color.white)
                            .frame(width: 20, height: 20)
                            .padding(2)
                            .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
                    }
                    .contentShape(Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(isOn ? "On" : "Off")
            .help(isOn ? "Turn off \(title.lowercased())" : "Turn on \(title.lowercased())")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Keeps custom inspector controls on the same label column as native form rows.
struct LabeledInspectorControl<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignerTokens.spacingM) {
            Text(label)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            content
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

/// A compact compound numeric field for inspectors: an inline leading label,
/// trailing editable value, and optional trailing unit in one outlined control.
/// Prefer this over split label/input rows so related values remain visually grouped.
struct PrecisionField: View {
    let label: String
    @Binding var value: Double
    var suffix: String = ""
    var onCancel: () -> Void = {}

    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: DesignerTokens.spacingS) {
            Text(label)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            TextField(
                "",
                value: $value,
                format: .number.precision(.fractionLength(0...2))
            )
            .textFieldStyle(.plain)
            .multilineTextAlignment(.trailing)
            .frame(minWidth: DesignerTokens.numericFieldWidth, maxWidth: .infinity)
            .focused($isFocused)
            .onExitCommand(perform: onCancel)
            .accessibilityLabel(label)

            if !suffix.isEmpty {
                Text(suffix)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, DesignerTokens.spacingS)
        .frame(maxWidth: .infinity, minHeight: DesignerTokens.controlHeight)
        .background(
            Color(nsColor: .controlBackgroundColor),
            in: RoundedRectangle(cornerRadius: DesignerTokens.cornerRadius - 3)
        )
        .overlay {
            RoundedRectangle(cornerRadius: DesignerTokens.cornerRadius - 3)
                .stroke(
                    isFocused ? Color.accentColor : Color(nsColor: .separatorColor).opacity(0.75),
                    lineWidth: isFocused ? 2 : 1
                )
        }
        .contentShape(RoundedRectangle(cornerRadius: DesignerTokens.cornerRadius - 3))
        .onTapGesture { isFocused = true }
        .help("Edit \(label.lowercased())")
    }
}

struct CanvasToolbarButtonStyle: ButtonStyle {
    var isSelected = false

    func makeBody(configuration: Configuration) -> some View {
        CanvasToolbarButtonBody(configuration: configuration, isSelected: isSelected)
    }

    private struct CanvasToolbarButtonBody: View {
        let configuration: Configuration
        let isSelected: Bool
        @State private var isHovering = false

        var body: some View {
            configuration.label
                .frame(minWidth: 30, minHeight: 28)
                .modifier(
                    CanvasToolbarChrome(
                        isSelected: isSelected,
                        isPressed: configuration.isPressed,
                        isHovering: isHovering
                    )
                )
                .onHover { isHovering = $0 }
        }
    }
}

/// Shared visual chrome for both simple and split canvas tools. Keep these values stable so adding
/// option chevrons does not change the toolbar's established hover behavior.
struct CanvasToolbarChrome: ViewModifier {
    let isSelected: Bool
    let isPressed: Bool
    let isHovering: Bool
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(Color.primary)
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(background)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color.primary, lineWidth: isHovering || isSelected ? 1 : 0)
            }
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .scaleEffect(isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: isHovering)
            .animation(.easeOut(duration: 0.08), value: isPressed)
            .accessibilityValue(isEnabled ? (isSelected ? "Selected" : "Available") : "Unavailable")
    }

    private var background: Color {
        if isPressed { return Color.primary.opacity(0.18) }
        if isSelected { return Color.accentColor.opacity(0.20) }
        if isHovering { return Color.primary.opacity(0.11) }
        return .clear
    }
}

extension View {
    /// A restrained level-4 surface elevation for floating editor chrome.
    func elevation4() -> some View {
        shadow(color: .black.opacity(0.20), radius: 2, y: 2)
            .shadow(color: .black.opacity(0.14), radius: 3, y: 4)
            .shadow(color: .black.opacity(0.12), radius: 5, y: 1)
    }

    /// A macOS pointer affordance for compact controls that otherwise have no button chrome.
    func pointingHandOnHover() -> some View {
        onContinuousHover { phase in
            switch phase {
            case .active: NSCursor.pointingHand.set()
            case .ended: NSCursor.arrow.set()
            }
        }
    }
}

struct DraftTextField: View {
    enum EscapeBehavior {
        case restore, clear
    }

    let title: String
    @Binding var value: String
    var axis: Axis = .horizontal
    var alignment: TextAlignment = .leading
    var plainStyle = false
    var escapeBehavior: EscapeBehavior = .restore
    var focusRequested: Binding<Bool>? = nil
    var onCommit: (String) -> String = { $0 }
    var onCommitted: (String) -> Void = { _ in }
    var onCancel: () -> Void = {}

    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if plainStyle {
                field.textFieldStyle(.plain)
            } else {
                field.textFieldStyle(.roundedBorder)
            }
        }
    }

    private var field: some View {
        TextField(title, text: $draft, axis: axis)
            .multilineTextAlignment(alignment)
            .focused($focused)
            .onAppear {
                draft = value
                applyFocusRequest()
            }
            .onChange(of: value) { _, newValue in
                if !focused { draft = newValue }
            }
            .onChange(of: focusRequested?.wrappedValue ?? false) { _, requested in
                if requested { applyFocusRequest() }
            }
            .onSubmit(commit)
            .onChange(of: focused) { wasFocused, isFocused in
                if wasFocused && !isFocused { commit() }
            }
            .onExitCommand {
                switch escapeBehavior {
                case .restore:
                    draft = value
                case .clear:
                    draft = ""
                    value = ""
                }
                focused = false
                onCancel()
            }
    }

    private func commit() {
        let committed = onCommit(draft)
        draft = committed
        value = committed
        onCommitted(committed)
    }

    private func applyFocusRequest() {
        guard focusRequested?.wrappedValue == true else { return }
        DispatchQueue.main.async {
            focused = true
            focusRequested?.wrappedValue = false
        }
    }
}
