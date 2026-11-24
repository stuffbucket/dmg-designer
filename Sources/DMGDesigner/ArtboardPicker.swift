import AppKit
import Observation
import SwiftUI

// Native window-style and editor-workspace artboard pickers, including generated gradients and
// workspace artboards saved by the user.

/// A generated gradient artboard: three colors blended corner to corner, with a soft light band across
/// them. Every preset is drawn, not stored as an image, so it renders at any size.
struct ArtboardGradient: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    /// Top leading to bottom trailing, six-digit RGB.
    let colors: [String]
    let highlight: String

    static let defaultID = "sunset"

    static let presets: [ArtboardGradient] = [
        generate("sunset", "Sunset", from: 0.02, to: 0.88),
        generate("ocean", "Ocean", from: 0.63, to: 0.52),
        generate("orchid", "Orchid", from: 0.78, to: 0.86, brightness: 0.6),
        generate("meadow", "Meadow", from: 0.20, to: 0.32, brightness: 0.62),
        generate("peach", "Peach", from: 0.09, to: 0.91),
        generate("graphite", "Graphite", from: 0, to: 0, saturation: 0, brightness: 0.22),
    ]

    /// The preset with this id; the first preset for an id no longer offered.
    static func preset(id: String) -> ArtboardGradient {
        presets.first { $0.id == id } ?? presets[0]
    }

    /// Start and end hue at the corners, the hue halfway between them (the short way round the wheel)
    /// in the middle, and a pale band of the middle hue.
    private static func generate(
        _ id: String,
        _ name: String,
        from start: Double,
        to end: Double,
        saturation: Double = 0.78,
        brightness: Double = 0.92
    ) -> ArtboardGradient {
        let middle = midHue(start, end)
        return ArtboardGradient(
            id: id,
            name: name,
            colors: [
                ColorMath.hex(hue: start, saturation: saturation, brightness: brightness),
                ColorMath.hex(hue: middle, saturation: saturation * 0.9, brightness: min(1, brightness + 0.06)),
                ColorMath.hex(hue: end, saturation: saturation, brightness: brightness * 0.72),
            ],
            highlight: ColorMath.hex(hue: middle, saturation: saturation * 0.35, brightness: 1)
        )
    }

    private static func midHue(_ a: Double, _ b: Double) -> Double {
        var delta = b - a
        if delta > 0.5 { delta -= 1 }
        if delta < -0.5 { delta += 1 }
        let mid = a + delta / 2
        return mid < 0 ? mid + 1 : mid
    }
}

enum ColorMath {
    static func hex(hue: Double, saturation: Double, brightness: Double) -> String {
        let color = NSColor(hue: hue, saturation: saturation, brightness: brightness, alpha: 1)
            .usingColorSpace(.sRGB) ?? .black
        return String(
            format: "%02X%02X%02X",
            Int(round(color.redComponent * 255)),
            Int(round(color.greenComponent * 255)),
            Int(round(color.blueComponent * 255))
        )
    }
}

struct ArtboardGradientView: View {
    let gradient: ArtboardGradient

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                LinearGradient(
                    colors: gradient.colors.map(Color.init(hex:)),
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                ArtboardWave()
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: gradient.highlight).opacity(0.85), Color(hex: gradient.highlight).opacity(0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .blur(radius: min(proxy.size.width, proxy.size.height) * 0.05)
            }
        }
        .clipped()
    }
}

/// A band that rises to a crest right of center and falls away, like the light in the system's
/// gradient wallpapers.
private struct ArtboardWave: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let h = rect.height
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + h * 0.82))
        path.addCurve(
            to: CGPoint(x: rect.minX + w * 0.62, y: rect.minY + h * 0.28),
            control1: CGPoint(x: rect.minX + w * 0.32, y: rect.minY + h * 0.98),
            control2: CGPoint(x: rect.minX + w * 0.42, y: rect.minY + h * 0.26)
        )
        path.addCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + h * 0.9),
            control1: CGPoint(x: rect.minX + w * 0.8, y: rect.minY + h * 0.3),
            control2: CGPoint(x: rect.minX + w * 0.86, y: rect.minY + h * 0.86)
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// Workspace artboards saved with Add Artboard…, kept across designs in the user's defaults. A file that
/// has since been moved or deleted is dropped when the list is read.
@MainActor
@Observable
final class WorkspaceArtboardLibrary {
    static let shared = WorkspaceArtboardLibrary()
    private static let key = "customArtboardBackgrounds"

    private(set) var paths: [String]

    private init() {
        let stored = UserDefaults.standard.stringArray(forKey: Self.key) ?? []
        paths = stored.filter { FileManager.default.fileExists(atPath: $0) }
    }

    func add(_ path: String) {
        guard !paths.contains(path) else { return }
        paths.append(path)
        save()
    }

    func remove(_ path: String) {
        paths.removeAll { $0 == path }
        save()
    }

    private func save() {
        UserDefaults.standard.set(paths, forKey: Self.key)
    }
}

/// The artboard as a split pill: a solid color on the left, a generated gradient or saved background on
/// the right. Each half opens its own popover; the half in use carries a ring.
struct ArtboardPill: View {
    @Binding var source: WorkspaceArtboardSource
    @Binding var colorHex: String
    @Binding var gradientID: String
    /// The editor workspace image, when the artboard uses a saved asset.
    let imagePath: String?
    let onSelectSaved: (String) -> Void
    let onAddArtboard: () -> Void

    @State private var colorsShown = false
    @State private var backgroundsShown = false

    private var usesBackground: Bool { source == .gradient || source == .image }

    var body: some View {
        HStack(spacing: 4) {
            Button {
                source = .color
                colorsShown = true
            } label: {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color(hex: colorHex))
                    .frame(width: 40, height: 24)
                    .overlay(ring(source == .color))
            }
            .buttonStyle(.plain)
            .help("Solid color")
            .accessibilityLabel("Solid color artboard")
            .accessibilityAddTraits(source == .color ? .isSelected : [])
            .popover(isPresented: $colorsShown, arrowEdge: .bottom) {
                ArtboardColorGrid(selection: $colorHex) { colorsShown = false }
            }

            Button {
                backgroundsShown = true
            } label: {
                backgroundThumbnail
                    .frame(width: 40, height: 24)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(3)
                            .background(Circle().fill(.black.opacity(0.35)))
                    }
                    .overlay(ring(usesBackground))
            }
            .buttonStyle(.plain)
            .help("Gradient or saved workspace artboard")
            .accessibilityLabel("Workspace artboard")
            .accessibilityAddTraits(usesBackground ? .isSelected : [])
            .popover(isPresented: $backgroundsShown, arrowEdge: .bottom) {
                ArtboardBackgroundGallery(
                    source: $source,
                    gradientID: $gradientID,
                    imagePath: imagePath,
                    onSelectSaved: { path in
                        onSelectSaved(path)
                        backgroundsShown = false
                    },
                    onAddArtboard: {
                        backgroundsShown = false
                        onAddArtboard()
                    },
                    onDone: { backgroundsShown = false }
                )
            }
        }
        .padding(4)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
        .overlay(Capsule().strokeBorder(Color(nsColor: .separatorColor).opacity(0.6)))
    }

    @ViewBuilder
    private var backgroundThumbnail: some View {
        if source == .image, let imagePath, let image = NSImage(contentsOfFile: imagePath) {
            Image(nsImage: image).resizable().scaledToFill()
        } else {
            ArtboardGradientView(gradient: ArtboardGradient.preset(id: gradientID))
        }
    }

    private func ring(_ shown: Bool) -> some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .strokeBorder(shown ? Color.accentColor : Color(nsColor: .separatorColor).opacity(0.5), lineWidth: shown ? 2 : 1)
    }
}

/// Grays, then six hues from light to dark: a row per hue, five shades each.
private struct ArtboardColorGrid: View {
    @Binding var selection: String
    let onDone: () -> Void

    static let rows: [[String]] = {
        let grays = ["FFFFFF", "C0C0C0", "808080", "404040", "000000"]
        let hues: [Double] = [0.01, 0.08, 0.13, 0.36, 0.59, 0.69]
        let shades: [(saturation: Double, brightness: Double)] = [
            (0.68, 0.92), (0.72, 0.76), (0.76, 0.56), (0.78, 0.38), (0.8, 0.18),
        ]
        return [grays] + hues.map { hue in
            shades.map { ColorMath.hex(hue: hue, saturation: $0.saturation, brightness: $0.brightness) }
        }
    }()

    var body: some View {
        VStack(spacing: 2) {
            ForEach(Self.rows, id: \.self) { row in
                HStack(spacing: 2) {
                    ForEach(row, id: \.self) { hex in
                        let selected = selection.uppercased() == hex
                        Button {
                            selection = hex
                            onDone()
                        } label: {
                            Rectangle()
                                .fill(Color(hex: hex))
                                .frame(width: 44, height: 34)
                                .overlay(
                                    Rectangle().strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2)
                                )
                        }
                        .buttonStyle(.plain)
                        .help("#\(hex)")
                        .accessibilityLabel("Color #\(hex)")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(14)
    }
}

/// Generated gradients and saved workspace artboards, three to a row, with Add Artboard… below.
private struct ArtboardBackgroundGallery: View {
    @Binding var source: WorkspaceArtboardSource
    @Binding var gradientID: String
    let imagePath: String?
    let onSelectSaved: (String) -> Void
    let onAddArtboard: () -> Void
    let onDone: () -> Void

    private let library = WorkspaceArtboardLibrary.shared
    /// A 76 pt thumbnail plus 3 pt each side for the selection ring.
    private let columns = Array(repeating: GridItem(.fixed(82), spacing: 10), count: 3)

    var body: some View {
        VStack(spacing: 14) {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(ArtboardGradient.presets) { gradient in
                    tile(selected: source == .gradient && gradientID == gradient.id) {
                        ArtboardGradientView(gradient: gradient)
                    } action: {
                        gradientID = gradient.id
                        source = .gradient
                        onDone()
                    }
                    .help(gradient.name)
                    .accessibilityLabel("\(gradient.name) gradient")
                }
                ForEach(library.paths, id: \.self) { path in
                    tile(selected: source == .image && imagePath == path) {
                        if let image = NSImage(contentsOfFile: path) {
                            Image(nsImage: image).resizable().scaledToFill()
                        } else {
                            Color.secondary.overlay(Image(systemName: "photo"))
                        }
                    } action: {
                        onSelectSaved(path)
                    }
                    .help(URL(fileURLWithPath: path).lastPathComponent)
                    .accessibilityLabel("Saved workspace artboard \(URL(fileURLWithPath: path).lastPathComponent)")
                    .contextMenu {
                        Button("Remove from Artboards") { library.remove(path) }
                    }
                }
            }

            Button(action: onAddArtboard) {
                Text("Add Artboard…")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .frame(width: 82 * 3 + 10 * 2 + 32)
    }

    private func tile<Content: View>(
        selected: Bool,
        @ViewBuilder content: () -> Content,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            content()
                .frame(width: 76, height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(3)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2.5)
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
