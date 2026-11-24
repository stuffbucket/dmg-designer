import AppKit
import SwiftUI
import WebKit

enum ResizeHandle: CaseIterable, Hashable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

    func point(in size: CGSize) -> CGPoint {
        switch self {
        case .topLeft: CGPoint(x: 0, y: 0)
        case .top: CGPoint(x: size.width / 2, y: 0)
        case .topRight: CGPoint(x: size.width, y: 0)
        case .right: CGPoint(x: size.width, y: size.height / 2)
        case .bottomRight: CGPoint(x: size.width, y: size.height)
        case .bottom: CGPoint(x: size.width / 2, y: size.height)
        case .bottomLeft: CGPoint(x: 0, y: size.height)
        case .left: CGPoint(x: 0, y: size.height / 2)
        }
    }
}

struct FinderWindowPreview: View {
    let style: BackgroundStyle
    let accentHex: String
    let volumeName: String
    let canvasWidth: Double
    let canvasHeight: Double
    let items: [CanvasItem]
    let iconSize: Double
    let textSize: Double
    let showGrain: Bool
    let showInstruction: Bool
    let arrowStyle: ArrowStyle
    let arrowColorHex: String
    let arrowWidth: Double
    let arrowX: Double
    let arrowY: Double
    let arrowCanvasWidth: Double
    let arrowCanvasHeight: Double
    let arrowSelected: Bool
    let selectedItemIDs: Set<UUID>
    var backgroundImage: NSImage? = nil
    var backgroundScaleMode: ImageScaleMode = .fill
    var artboardSource: ArtboardSource = .template
    var artboardColorHex: String = "F2F1EE"
    var webBackgroundURL: String = ""
    var previewAppearance: PreviewAppearance = .system
    var windowCornerRadius: Double = 16
    var iconProvider: ((CanvasItem) -> NSImage?)? = nil
    var arrowGesture: AnyGesture<DragGesture.Value>? = nil
    var arrowResizeGesture: ((ResizeHandle) -> AnyGesture<DragGesture.Value>)? = nil
    var itemGesture: ((CanvasItem) -> AnyGesture<DragGesture.Value>)?
    var resizeGesture: ((CanvasItem, ResizeHandle) -> AnyGesture<DragGesture.Value>)? = nil
    var onSelectArrow: (() -> Void)? = nil
    var onVolumeNameChange: ((String) -> Void)? = nil
    var onCancelEditing: (() -> Void)? = nil
    var onSelect: ((UUID) -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            ZStack(alignment: .topLeading) {
                DesignerBackground(
                    style: style,
                    accentHex: accentHex,
                    volumeName: volumeName,
                    canvasWidth: canvasWidth,
                    canvasHeight: canvasHeight,
                    showGrain: showGrain,
                    showInstruction: showInstruction,
                    customImage: backgroundImage,
                    imageScaleMode: backgroundScaleMode,
                    artboardSource: artboardSource,
                    artboardColorHex: artboardColorHex,
                    webURL: webBackgroundURL
                )

                installArrow

                ForEach(items) { item in
                    if !item.isInstallInstruction || showInstruction {
                        let itemWidth = item.kind.isArtwork ? max(item.width, 24) + 12 : (item.width > 0 ? item.width : iconSize) + 48
                        let itemHeight = item.kind.isArtwork ? max(item.height, 24) + 12 : (item.height > 0 ? item.height : iconSize) + textSize + 34
                        ZStack {
                            InstallerItemView(
                                item: item,
                                size: iconSize,
                                textSize: textSize,
                                isSelected: selectedItemIDs.contains(item.id),
                                appIcon: iconProvider?(item)
                            )
                            .frame(width: itemWidth, height: itemHeight)
                            .contentShape(Rectangle())
                            .onTapGesture { onSelect?(item.id) }
                            .applyGesture(itemGesture?(item))

                            if selectedItemIDs.count == 1, selectedItemIDs.contains(item.id), let resizeGesture {
                                ResizeHandles(item: item, gestureProvider: resizeGesture)
                                    .frame(width: itemWidth, height: itemHeight)
                            }
                        }
                        .frame(width: itemWidth, height: itemHeight)
                        .position(x: item.x, y: item.y)
                        .zIndex(item.zIndex)
                    }
                }
            }
            .frame(width: canvasWidth, height: canvasHeight)
            .clipped()
        }
        .frame(width: canvasWidth, height: canvasHeight + 34)
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: windowCornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: windowCornerRadius, style: .continuous)
                .stroke(.black.opacity(0.13), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.16), radius: 24, y: 12)
        .environment(\.colorScheme, previewColorScheme)
    }

    private var previewColorScheme: ColorScheme {
        switch previewAppearance {
        case .light: .light
        case .dark: .dark
        case .system: NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
        }
    }

    private var titleBar: some View {
        ZStack {
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.96))
            if let onVolumeNameChange {
                DraftTextField(
                    title: "Volume name",
                    value: Binding(get: { volumeName }, set: { newValue in onVolumeNameChange(newValue) }),
                    alignment: .center,
                    plainStyle: true,
                    onCancel: { onCancelEditing?() }
                )
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: 260)
            } else {
                Text(volumeName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Circle().fill(Color(red: 1, green: 0.37, blue: 0.34))
                Circle().fill(Color(red: 1, green: 0.75, blue: 0.18))
                Circle().fill(Color(red: 0.16, green: 0.78, blue: 0.35))
                Spacer()
            }
            .frame(height: 12)
            .padding(.horizontal, 14)
        }
        .frame(height: 34)
        .overlay(alignment: .bottom) { Divider() }
    }

    @ViewBuilder
    private var installArrow: some View {
        if arrowStyle != .none {
            ZStack {
                InstallArrowShape(style: arrowStyle)
                    .stroke(
                        Color(hex: arrowColorHex),
                        style: StrokeStyle(lineWidth: arrowWidth, lineCap: .round, lineJoin: .round)
                    )
                    .padding(8)
                    .contentShape(Rectangle())
                    .onTapGesture { onSelectArrow?() }
                    .applyGesture(arrowGesture)
                if arrowSelected, let arrowResizeGesture {
                    HandleOverlay(gestureProvider: arrowResizeGesture)
                }
            }
            .frame(width: arrowCanvasWidth + 16, height: arrowCanvasHeight + 16)
            .overlay {
                RoundedRectangle(cornerRadius: 7)
                    .stroke(arrowSelected ? Color.accentColor : .clear, lineWidth: 2)
            }
            .position(x: arrowX, y: arrowY)
        }
    }
}

private extension View {
    @ViewBuilder
    func applyGesture(_ gesture: AnyGesture<DragGesture.Value>?) -> some View {
        if let gesture {
            self.gesture(gesture)
        } else {
            self
        }
    }
}

private struct ResizeHandles: View {
    let item: CanvasItem
    let gestureProvider: (CanvasItem, ResizeHandle) -> AnyGesture<DragGesture.Value>

    var body: some View {
        HandleOverlay { handle in gestureProvider(item, handle) }
    }
}

private struct HandleOverlay: View {
    let gestureProvider: (ResizeHandle) -> AnyGesture<DragGesture.Value>

    var body: some View {
        GeometryReader { proxy in
            ForEach(ResizeHandle.allCases, id: \.self) { handle in
                RoundedRectangle(cornerRadius: 2)
                    .fill(.white)
                    .overlay { RoundedRectangle(cornerRadius: 2).stroke(Color.accentColor, lineWidth: 1.5) }
                    .frame(width: 8, height: 8)
                    .contentShape(Rectangle().inset(by: -6))
                    .position(handle.point(in: proxy.size))
                    .gesture(gestureProvider(handle))
            }
        }
    }
}

struct InstallArrowShape: Shape {
    let style: ArrowStyle

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let midY = rect.midY
        let tip = CGPoint(x: rect.maxX - 8, y: midY)

        switch style {
        case .curved:
            path.move(to: CGPoint(x: 2, y: midY))
            path.addCurve(
                to: tip,
                control1: CGPoint(x: rect.width * 0.32, y: 2),
                control2: CGPoint(x: rect.width * 0.58, y: rect.maxY - 2)
            )
        case .straight:
            path.move(to: CGPoint(x: 2, y: midY))
            path.addLine(to: tip)
        case .elbow:
            path.move(to: CGPoint(x: 2, y: rect.height * 0.28))
            path.addLine(to: CGPoint(x: rect.width * 0.52, y: rect.height * 0.28))
            path.addQuadCurve(to: CGPoint(x: rect.width * 0.62, y: midY), control: CGPoint(x: rect.width * 0.62, y: rect.height * 0.28))
            path.addLine(to: tip)
        case .handDrawn:
            path.move(to: CGPoint(x: 2, y: midY + 2))
            path.addCurve(
                to: tip,
                control1: CGPoint(x: rect.width * 0.24, y: -1),
                control2: CGPoint(x: rect.width * 0.62, y: rect.maxY + 1)
            )
            path.move(to: CGPoint(x: 3, y: midY - 1))
            path.addCurve(
                to: CGPoint(x: tip.x - 1, y: tip.y - 1),
                control1: CGPoint(x: rect.width * 0.25, y: 2),
                control2: CGPoint(x: rect.width * 0.62, y: rect.maxY - 2)
            )
        case .none:
            break
        }

        if style != .none {
            path.move(to: CGPoint(x: tip.x - 12, y: tip.y - 9))
            path.addLine(to: tip)
            path.addLine(to: CGPoint(x: tip.x - 12, y: tip.y + 9))
        }
        return path
    }
}

struct InstallerItemView: View {
    let item: CanvasItem
    let size: Double
    let textSize: Double
    let isSelected: Bool
    let appIcon: NSImage?

    var body: some View {
        Group {
            if item.kind.isArtwork {
                artworkContent
                    .frame(width: max(item.width, 24), height: max(item.height, 24))
                    .padding(6)
                    .overlay(selectionBorder)
            } else {
                VStack(spacing: 7) {
                    icon
                        .frame(width: item.width > 0 ? item.width : size, height: item.height > 0 ? item.height : size)
                        .clipShape(RoundedRectangle(cornerRadius: item.cornerRadius, style: .continuous))
                    itemLabel
                }
                .padding(8)
                .overlay(selectionBorder)
            }
        }
        .opacity(item.opacity)
        .rotationEffect(.degrees(item.rotation))
    }

    private var selectionBorder: some View {
        RoundedRectangle(cornerRadius: 10)
            .stroke(isSelected ? Color.accentColor : .clear, lineWidth: 2)
    }

    @ViewBuilder
    private var itemLabel: some View {
        let label = Text(item.label)
            .font(.system(size: textSize, weight: .medium))
            .lineLimit(1)
            .foregroundStyle(Color(hex: item.labelTextHex))

        switch item.labelBackdrop {
        case .none:
            label.padding(.horizontal, 3).padding(.vertical, 1)
        case .pill:
            label
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color(hex: item.labelBackdropHex).opacity(0.88), in: Capsule())
        case .plate:
            label
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color(hex: item.labelBackdropHex).opacity(0.88), in: RoundedRectangle(cornerRadius: 6))
        }
    }

    @ViewBuilder
    private var artworkContent: some View {
        switch item.kind {
        case .image:
            if let appIcon {
                artworkImage(appIcon)
            } else {
                ContentUnavailableView("Choose Image", systemImage: "photo", description: Text("Select this layer in the inspector"))
            }
        case .text:
            Text(item.label)
                .font(item.fontFamily == "System" ? .system(size: item.fontSize) : .custom(item.fontFamily, size: item.fontSize))
                .fontWeight(item.fontWeight.fontWeight)
                .tracking(item.letterSpacing)
                .lineSpacing(item.lineSpacing)
                .foregroundStyle(Color(hex: item.labelTextHex))
                .multilineTextAlignment(item.textAlignment.textAlignment)
                .frame(maxWidth: .infinity, alignment: textFrameAlignment)
        case .symbol:
            Image(systemName: item.symbolName)
                .resizable()
                .scaledToFit()
                .foregroundStyle(Color(hex: item.labelTextHex))
                .padding(10)
        case .shape:
            RoundedRectangle(cornerRadius: item.cornerRadius, style: .continuous)
                .fill(Color(hex: item.labelBackdropHex))
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func artworkImage(_ image: NSImage) -> some View {
        switch item.imageScaleMode {
        case .fill, .crop:
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFill()
                .clipped()
        case .fit:
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
        case .tile:
            Image(nsImage: image)
                .resizable(resizingMode: .tile)
        }
    }

    private var textFrameAlignment: Alignment {
        switch item.textAlignment {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    @ViewBuilder
    private var icon: some View {
        switch item.kind {
        case .application:
            if let appIcon {
                Image(nsImage: appIcon)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: item.cornerRadius, style: .continuous))
                    .shadow(color: .black.opacity(0.22), radius: 7, y: 4)
            } else {
                RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.21, green: 0.34, blue: 0.95), Color(red: 0.49, green: 0.29, blue: 0.96)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay {
                        Image(systemName: "sparkles.rectangle.stack.fill")
                            .font(.system(size: size * 0.42, weight: .medium))
                            .foregroundStyle(.white.opacity(0.94))
                    }
                    .shadow(color: .black.opacity(0.22), radius: 7, y: 4)
            }
        case .applicationsLink:
            Image(nsImage: NSWorkspace.shared.icon(forFile: "/Applications"))
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .shadow(color: .black.opacity(0.2), radius: 5, y: 3)
        case .file, .folder, .symlink:
            if let appIcon {
                Image(nsImage: appIcon)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: item.cornerRadius, style: .continuous))
            } else {
                Image(systemName: item.systemImage)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.blue)
                    .padding(8)
            }
        case .image, .text, .symbol, .shape:
            EmptyView()
        }
    }
}

struct DesignerBackground: View {
    let style: BackgroundStyle
    let accentHex: String
    let volumeName: String
    let canvasWidth: Double
    let canvasHeight: Double
    let showGrain: Bool
    let showInstruction: Bool
    let customImage: NSImage?
    let imageScaleMode: ImageScaleMode
    let artboardSource: ArtboardSource
    let artboardColorHex: String
    let webURL: String

    private var accent: Color { Color(hex: accentHex) }

    var body: some View {
        ZStack {
            artboard
            if showGrain { GrainOverlay().opacity(0.15) }
        }
        .frame(width: canvasWidth, height: canvasHeight)
    }

    @ViewBuilder
    private var artboard: some View {
        switch artboardSource {
        case .template:
            base
            artwork
        case .color:
            Color(hex: artboardColorHex)
        case .image, .desktop:
            if let customImage {
                customBackground(customImage)
            } else {
                Color(hex: artboardColorHex)
            }
        case .web:
            if let url = URL(string: webURL), !webURL.isEmpty {
                WebBackgroundView(url: url)
            } else {
                Color(hex: artboardColorHex)
            }
        }
    }

    @ViewBuilder
    private func customBackground(_ image: NSImage) -> some View {
        switch imageScaleMode {
        case .fill, .crop:
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFill()
                .frame(width: canvasWidth, height: canvasHeight)
                .clipped()
        case .fit:
            Color.black.opacity(0.06)
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: canvasWidth, height: canvasHeight)
        case .tile:
            Image(nsImage: image)
                .resizable(resizingMode: .tile)
                .frame(width: canvasWidth, height: canvasHeight)
                .clipped()
        }
    }

    @ViewBuilder
    private var base: some View {
        switch style {
        case .blueprint:
            Color(red: 0.95, green: 0.95, blue: 0.93)
        case .glass:
            LinearGradient(
                colors: [Color(red: 0.08, green: 0.19, blue: 0.38), Color(red: 0.18, green: 0.54, blue: 0.74), Color(red: 0.53, green: 0.82, blue: 0.89)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .aurora:
            LinearGradient(
                colors: [Color(red: 0.08, green: 0.03, blue: 0.22), Color(red: 0.18, green: 0.07, blue: 0.38), Color(red: 0.03, green: 0.25, blue: 0.34)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .editorial:
            Color(red: 0.95, green: 0.91, blue: 0.83)
        case .minimal:
            LinearGradient(colors: [.white, Color(red: 0.94, green: 0.95, blue: 0.97)], startPoint: .top, endPoint: .bottom)
        }
    }

    @ViewBuilder
    private var artwork: some View {
        switch style {
        case .blueprint:
            HStack(spacing: 0) {
                ZStack {
                    accent
                    EtchedBirdArtwork()
                        .frame(width: 300, height: 430)
                        .offset(x: -24, y: 28)
                }
                .frame(width: 232)
                Rectangle().fill(.black.opacity(0.75)).frame(width: 2)
                ZStack(alignment: .topLeading) {
                    Color.clear
                    VStack(alignment: .leading, spacing: 9) {
                        Text(volumeName)
                            .font(.system(size: 31, weight: .bold, design: .rounded))
                        Rectangle().fill(.black.opacity(0.55)).frame(height: 1)
                            .overlay(alignment: .leading) {
                                Diamond().fill(accent).frame(width: 12, height: 12)
                            }
                        Text("OPEN  ·  DRAG  ·  DONE")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 38)
                    .padding(.horizontal, 30)
                    if showInstruction {
                        VStack(spacing: 8) {
                            Rectangle().fill(.black.opacity(0.42)).frame(height: 1)
                            Text("DRAG ONTO APPLICATIONS TO INSTALL")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .tracking(1.7)
                                .foregroundStyle(.black.opacity(0.58))
                        }
                        .padding(.horizontal, 30)
                        .padding(.bottom, 25)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
            }
        case .glass:
            ZStack {
                Circle().fill(.cyan.opacity(0.42)).frame(width: 280).blur(radius: 42).offset(x: 220, y: -130)
                Circle().fill(Color(hex: accentHex).opacity(0.38)).frame(width: 220).blur(radius: 50).offset(x: -250, y: 150)
            }
        case .aurora:
            ZStack {
                Ellipse().fill(.purple.opacity(0.72)).frame(width: 430, height: 190).blur(radius: 55).rotationEffect(.degrees(-20)).offset(x: -170, y: -110)
                Ellipse().fill(.cyan.opacity(0.55)).frame(width: 410, height: 160).blur(radius: 60).rotationEffect(.degrees(18)).offset(x: 210, y: 100)
                Ellipse().fill(.pink.opacity(0.42)).frame(width: 330, height: 120).blur(radius: 48).offset(x: 0, y: 170)
                if showInstruction {
                    Text("MOVE TO APPLICATIONS")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .tracking(2.2)
                        .foregroundStyle(.white.opacity(0.72))
                        .offset(y: 160)
                }
            }
        case .editorial:
            ZStack(alignment: .topLeading) {
                Rectangle().fill(accent).frame(width: 18).padding(.leading, 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text("INSTALLATION")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .tracking(2)
                    Text(volumeName.uppercased())
                        .font(.system(size: 34, weight: .black, design: .serif))
                    Text("A simple move from here to there.")
                        .font(.system(size: 13, design: .serif))
                        .foregroundStyle(.secondary)
                }
                .padding(.leading, 72)
                .padding(.top, 34)
                Rectangle().fill(.black.opacity(0.68)).frame(width: 2, height: 205).offset(x: 622, y: 32)
                if showInstruction {
                    Text("01  OPEN    02  DRAG    03  LAUNCH")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .tracking(1.2)
                        .offset(x: 72, y: 362)
                }
            }
        case .minimal:
            ZStack {
                RoundedRectangle(cornerRadius: 28)
                    .fill(.white.opacity(0.58))
                    .frame(width: 520, height: 250)
                    .overlay { RoundedRectangle(cornerRadius: 28).stroke(.black.opacity(0.06)) }
                if showInstruction {
                    Text("Drag your app to Applications")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .offset(y: 158)
                }
            }
        }
    }
}

struct EtchedBirdArtwork: View {
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                RavenSilhouette()
                    .fill(Color.black.opacity(0.96))

                Canvas { context, size in
                    for index in 0..<58 {
                        let y = CGFloat(index) * 8 - 30
                        let offset = CGFloat((index * 19) % 42)
                        var hatch = Path()
                        hatch.move(to: CGPoint(x: -80 + offset, y: y + 48))
                        hatch.addCurve(
                            to: CGPoint(x: size.width + 70, y: y - 36),
                            control1: CGPoint(x: size.width * 0.28, y: y + 18),
                            control2: CGPoint(x: size.width * 0.72, y: y - 64)
                        )
                        context.stroke(
                            hatch,
                            with: .color(.white.opacity(index.isMultiple(of: 4) ? 0.95 : 0.7)),
                            lineWidth: index.isMultiple(of: 5) ? 2.8 : 1.25
                        )
                    }
                }
                .mask { RavenSilhouette().padding(2) }

                Canvas { context, size in
                    let contours: [(CGPoint, CGPoint, CGPoint, CGPoint)] = [
                        (CGPoint(x: size.width * 0.08, y: size.height * 0.78), CGPoint(x: size.width * 0.22, y: size.height * 0.58), CGPoint(x: size.width * 0.46, y: size.height * 0.52), CGPoint(x: size.width * 0.60, y: size.height * 0.68)),
                        (CGPoint(x: size.width * 0.04, y: size.height * 0.87), CGPoint(x: size.width * 0.25, y: size.height * 0.70), CGPoint(x: size.width * 0.50, y: size.height * 0.70), CGPoint(x: size.width * 0.69, y: size.height * 0.87)),
                        (CGPoint(x: size.width * 0.34, y: size.height * 0.43), CGPoint(x: size.width * 0.46, y: size.height * 0.32), CGPoint(x: size.width * 0.61, y: size.height * 0.31), CGPoint(x: size.width * 0.73, y: size.height * 0.38)),
                        (CGPoint(x: size.width * 0.27, y: size.height * 0.50), CGPoint(x: size.width * 0.43, y: size.height * 0.43), CGPoint(x: size.width * 0.58, y: size.height * 0.45), CGPoint(x: size.width * 0.72, y: size.height * 0.54))
                    ]
                    for contour in contours {
                        var feather = Path()
                        feather.move(to: contour.0)
                        feather.addCurve(to: contour.3, control1: contour.1, control2: contour.2)
                        context.stroke(feather, with: .color(.white.opacity(0.92)), lineWidth: 3)
                    }
                }
                .mask { RavenSilhouette().padding(2) }

                Circle()
                    .fill(.white)
                    .frame(width: 16, height: 16)
                    .overlay { Circle().fill(.black).frame(width: 6, height: 6) }
                    .position(x: proxy.size.width * 0.70, y: proxy.size.height * 0.30)
            }
        }
    }
}

struct RavenSilhouette: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()
        path.move(to: CGPoint(x: -w * 0.06, y: h * 1.04))
        path.addCurve(
            to: CGPoint(x: w * 0.18, y: h * 0.48),
            control1: CGPoint(x: w * 0.00, y: h * 0.82),
            control2: CGPoint(x: w * 0.04, y: h * 0.58)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.49, y: h * 0.24),
            control1: CGPoint(x: w * 0.27, y: h * 0.34),
            control2: CGPoint(x: w * 0.37, y: h * 0.25)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.75, y: h * 0.24),
            control1: CGPoint(x: w * 0.59, y: h * 0.18),
            control2: CGPoint(x: w * 0.70, y: h * 0.19)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.84, y: h * 0.31),
            control1: CGPoint(x: w * 0.80, y: h * 0.26),
            control2: CGPoint(x: w * 0.82, y: h * 0.28)
        )
        path.addLine(to: CGPoint(x: w * 1.08, y: h * 0.35))
        path.addQuadCurve(
            to: CGPoint(x: w * 0.83, y: h * 0.41),
            control: CGPoint(x: w * 0.96, y: h * 0.42)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.76, y: h * 0.53),
            control1: CGPoint(x: w * 0.81, y: h * 0.45),
            control2: CGPoint(x: w * 0.78, y: h * 0.49)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.89, y: h * 1.04),
            control1: CGPoint(x: w * 0.90, y: h * 0.68),
            control2: CGPoint(x: w * 0.94, y: h * 0.86)
        )
        path.closeSubpath()
        return path
    }
}

struct Diamond: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        path.closeSubpath()
        return path
    }
}

struct GrainOverlay: View {
    var body: some View {
        Canvas { context, size in
            for index in 0..<650 {
                let x = pseudoRandom(index * 17 + 3) * size.width
                let y = pseudoRandom(index * 29 + 11) * size.height
                let alpha = 0.08 + pseudoRandom(index * 7) * 0.16
                context.fill(
                    Path(ellipseIn: CGRect(x: x, y: y, width: 1.1, height: 1.1)),
                    with: .color(.black.opacity(alpha))
                )
            }
        }
        .blendMode(.multiply)
        .allowsHitTesting(false)
    }

    private func pseudoRandom(_ seed: Int) -> Double {
        let value = sin(Double(seed) * 12.9898) * 43758.5453
        return value - floor(value)
    }
}

private struct WebBackgroundView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.setValue(false, forKey: "drawsBackground")
        view.load(URLRequest(url: url))
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        if view.url != url { view.load(URLRequest(url: url)) }
    }
}
