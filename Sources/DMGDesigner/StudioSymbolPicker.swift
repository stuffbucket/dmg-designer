import AppKit
import SwiftUI

/// A compact inspector row that presents a searchable, keyboard-friendly SF Symbols picker.
public struct StudioSymbolPicker: View {
    @Binding private var symbolName: String

    private let title: String
    private let dismissesOnSelection: Bool

    @State private var isPresented = false
    @State private var query = ""
    @State private var category: StudioSymbolCategory = .all
    @State private var availableOptions: [StudioSymbolOption] = []
    @FocusState private var focus: StudioSymbolFocus?

    /// Creates an SF Symbols picker suitable for a compact inspector.
    ///
    /// - Parameters:
    ///   - title: The label shown in the inspector row.
    ///   - symbolName: A binding containing an SF Symbol name.
    ///   - dismissesOnSelection: Whether choosing a symbol closes the popover.
    public init(
        _ title: String,
        symbolName: Binding<String>,
        dismissesOnSelection: Bool = true
    ) {
        self.title = title
        self._symbolName = symbolName
        self.dismissesOnSelection = dismissesOnSelection
    }

    public var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            HStack(spacing: DesignerTokens.spacingS) {
                symbolPreview
                    .frame(width: 24, height: 20)

                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: DesignerTokens.spacingS)

                Text(symbolName.isEmpty ? "Choose…" : symbolName)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, DesignerTokens.spacingS)
            .frame(maxWidth: .infinity, minHeight: DesignerTokens.controlHeight)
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
        .popover(isPresented: $isPresented, arrowEdge: .trailing) {
            pickerPanel
        }
        .accessibilityLabel(title)
        .accessibilityValue(accessibilitySymbolName)
        .help(symbolIsAvailable(symbolName) ? symbolName : "Choose an available SF Symbol")
    }

    @ViewBuilder
    private var symbolPreview: some View {
        if symbolIsAvailable(symbolName) {
            Image(systemName: symbolName)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.primary)
                .accessibilityHidden(true)
        } else {
            Image(systemName: "questionmark.square.dashed")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }

    private var pickerPanel: some View {
        VStack(alignment: .leading, spacing: DesignerTokens.spacingM) {
            searchField
            categoryStrip
            Divider()
            resultsHeader
            resultsGrid
            keyboardHint
        }
        .padding(DesignerTokens.inspectorPadding)
        .frame(width: 420, height: 430)
        .onAppear(perform: preparePicker)
        .onExitCommand {
            isPresented = false
        }
    }

    private var searchField: some View {
        HStack(spacing: DesignerTokens.spacingS) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            TextField("Search symbols", text: $query)
                .textFieldStyle(.plain)
                .focused($focus, equals: .search)
                .onSubmit(selectFirstResult)
                .onKeyPress(.downArrow) {
                    focusResult(at: 0)
                }

            if !query.isEmpty {
                Button {
                    query = ""
                    focus = .search
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help("Clear search")
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, DesignerTokens.spacingS)
        .frame(minHeight: DesignerTokens.controlHeight)
        .background(.quaternary.opacity(0.28), in: RoundedRectangle(cornerRadius: DesignerTokens.cornerRadius - 3))
        .overlay {
            RoundedRectangle(cornerRadius: DesignerTokens.cornerRadius - 3)
                .stroke(
                    focus == .search ? Color.accentColor : Color(nsColor: .separatorColor).opacity(0.7),
                    lineWidth: 1
                )
        }
    }

    private var categoryStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: DesignerTokens.spacingXS) {
                ForEach(StudioSymbolCategory.allCases) { item in
                    Button {
                        category = item
                        focus = .search
                    } label: {
                        Label(item.title, systemImage: item.systemImage)
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, DesignerTokens.spacingS)
                            .frame(minHeight: DesignerTokens.controlHeight - 4)
                            .foregroundStyle(category == item ? Color.white : Color.primary)
                            .background(
                                category == item ? Color.accentColor : Color(nsColor: .controlBackgroundColor),
                                in: Capsule()
                            )
                            .overlay {
                                if category != item {
                                    Capsule().stroke(.separator.opacity(0.65), lineWidth: 1)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(category == item ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
        .accessibilityLabel("Symbol categories")
    }

    private var resultsHeader: some View {
        HStack(spacing: DesignerTokens.spacingS) {
            Text(query.isEmpty ? category.title : "Search Results")
                .font(.system(size: 11, weight: .semibold))

            Spacer()

            Text("\(filteredOptions.count)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var resultsGrid: some View {
        if filteredOptions.isEmpty {
            ContentUnavailableView {
                Label("No Symbols", systemImage: "magnifyingglass")
            } description: {
                Text(query.isEmpty ? "No symbols in this group are available on this Mac." : "Try another name or category.")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: gridColumns, spacing: DesignerTokens.spacingS) {
                        ForEach(Array(filteredOptions.enumerated()), id: \.element.name) { index, option in
                            symbolButton(option, at: index)
                                .id(option.name)
                        }
                    }
                    .padding(.vertical, DesignerTokens.spacingXS)
                }
                .onChange(of: focus) { _, newFocus in
                    guard case let .symbol(name) = newFocus else { return }
                    withAnimation(.easeOut(duration: 0.12)) {
                        proxy.scrollTo(name, anchor: .center)
                    }
                }
            }
        }
    }

    private var keyboardHint: some View {
        HStack(spacing: DesignerTokens.spacingS) {
            Label("Tab or arrow keys to navigate", systemImage: "keyboard")
            Spacer()
            Text("Return to choose")
        }
        .font(.system(size: 9))
        .foregroundStyle(.tertiary)
        .accessibilityHidden(true)
    }

    private func symbolButton(_ option: StudioSymbolOption, at index: Int) -> some View {
        let isSelected = symbolName == option.name
        let isFocused = focus == .symbol(option.name)

        return Button {
            choose(option.name)
        } label: {
            Image(systemName: option.name)
                .font(.system(size: 18, weight: .regular))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .frame(maxWidth: .infinity, minHeight: 38)
                .contentShape(Rectangle())
                .background(
                    isSelected ? Color.accentColor : Color(nsColor: .controlBackgroundColor),
                    in: RoundedRectangle(cornerRadius: DesignerTokens.cornerRadius - 4)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: DesignerTokens.cornerRadius - 4)
                        .stroke(
                            isFocused ? Color.accentColor : Color(nsColor: .separatorColor).opacity(0.55),
                            lineWidth: isFocused ? 2 : 1
                        )
                }
        }
        .buttonStyle(.plain)
        .focused($focus, equals: .symbol(option.name))
        .onHover { hovering in
            if hovering {
                focus = .symbol(option.name)
            }
        }
        .onKeyPress(.leftArrow) {
            moveFocus(from: index, by: -1)
        }
        .onKeyPress(.rightArrow) {
            moveFocus(from: index, by: 1)
        }
        .onKeyPress(.upArrow) {
            moveFocus(from: index, by: -gridColumnCount)
        }
        .onKeyPress(.downArrow) {
            moveFocus(from: index, by: gridColumnCount)
        }
        .help(option.name)
        .accessibilityLabel(option.spokenName)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var gridColumnCount: Int { 7 }

    private var gridColumns: [GridItem] {
        Array(
            repeating: GridItem(.flexible(), spacing: DesignerTokens.spacingS),
            count: gridColumnCount
        )
    }

    private var filteredOptions: [StudioSymbolOption] {
        let scoped = category == .all
            ? availableOptions
            : availableOptions.filter { $0.category == category }
        let terms = searchTerms

        guard !terms.isEmpty else { return scoped }

        return scoped.compactMap { option -> (StudioSymbolOption, Int)? in
            guard let score = option.searchScore(for: terms) else { return nil }
            return (option, score)
        }
        .sorted {
            if $0.1 == $1.1 { return $0.0.name < $1.0.name }
            return $0.1 < $1.1
        }
        .map(\.0)
    }

    private var searchTerms: [String] {
        query
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace || $0 == "." || $0 == "-" || $0 == "_" })
            .map(String.init)
    }

    private var accessibilitySymbolName: String {
        if symbolName.isEmpty { return "No symbol selected" }
        if symbolIsAvailable(symbolName) { return symbolName.replacingOccurrences(of: ".", with: " ") }
        return "\(symbolName), unavailable"
    }

    private func preparePicker() {
        if availableOptions.isEmpty {
            var seen = Set<String>()
            availableOptions = StudioSymbolCatalog.sections.flatMap { category, names in
                names.compactMap { name in
                    guard seen.insert(name).inserted, symbolIsAvailable(name) else { return nil }
                    return StudioSymbolOption(name: name, category: category)
                }
            }
        }

        query = ""
        category = .all
        focus = .search
    }

    private func symbolIsAvailable(_ name: String) -> Bool {
        guard !name.isEmpty else { return false }
        return NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
    }

    private func selectFirstResult() {
        guard let first = filteredOptions.first else { return }
        choose(first.name)
    }

    private func choose(_ name: String) {
        symbolName = name
        if dismissesOnSelection {
            isPresented = false
        } else {
            focus = .symbol(name)
        }
    }

    private func focusResult(at index: Int) -> KeyPress.Result {
        guard filteredOptions.indices.contains(index) else { return .ignored }
        focus = .symbol(filteredOptions[index].name)
        return .handled
    }

    private func moveFocus(from index: Int, by offset: Int) -> KeyPress.Result {
        let destination = min(max(index + offset, 0), filteredOptions.count - 1)
        guard filteredOptions.indices.contains(destination), destination != index else {
            return .ignored
        }
        focus = .symbol(filteredOptions[destination].name)
        return .handled
    }
}

private enum StudioSymbolFocus: Hashable {
    case search
    case symbol(String)
}

private enum StudioSymbolCategory: String, CaseIterable, Identifiable {
    case all
    case interface
    case files
    case communication
    case media
    case devices
    case shapes
    case people
    case nature
    case transport

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .interface: "Interface"
        case .files: "Files"
        case .communication: "Communication"
        case .media: "Media"
        case .devices: "Devices"
        case .shapes: "Shapes"
        case .people: "People"
        case .nature: "Nature"
        case .transport: "Transport"
        }
    }

    var systemImage: String {
        switch self {
        case .all: "square.grid.2x2"
        case .interface: "slider.horizontal.3"
        case .files: "folder"
        case .communication: "bubble.left.and.bubble.right"
        case .media: "play.rectangle"
        case .devices: "desktopcomputer"
        case .shapes: "square.on.circle"
        case .people: "person.2"
        case .nature: "leaf"
        case .transport: "car"
        }
    }
}

private struct StudioSymbolOption: Hashable {
    let name: String
    let category: StudioSymbolCategory

    var spokenName: String {
        name.replacingOccurrences(of: ".", with: " ")
    }

    func searchScore(for terms: [String]) -> Int? {
        let components = name.split(separator: ".").map(String.init)
        var total = 0

        for term in terms {
            if name == term {
                total += 0
            } else if name.hasPrefix(term) {
                total += 1
            } else if components.contains(where: { $0.hasPrefix(term) }) {
                total += 2
            } else if name.contains(term) {
                total += 3
            } else if name.isSubsequence(of: term) {
                total += 6
            } else {
                return nil
            }
        }
        return total
    }
}

private extension String {
    func isSubsequence(of query: String) -> Bool {
        var candidateIndex = startIndex
        for character in query {
            guard candidateIndex < endIndex,
                  let match = self[candidateIndex...].firstIndex(of: character) else {
                return false
            }
            candidateIndex = index(after: match)
        }
        return true
    }
}

private enum StudioSymbolCatalog {
    static let sections: [(StudioSymbolCategory, [String])] = [
        (.interface, [
            "plus", "minus", "xmark", "checkmark", "chevron.left", "chevron.right",
            "chevron.up", "chevron.down", "arrow.left", "arrow.right", "arrow.up", "arrow.down",
            "arrow.clockwise", "arrow.counterclockwise", "arrow.up.arrow.down", "arrow.left.arrow.right",
            "slider.horizontal.3", "line.3.horizontal", "ellipsis", "ellipsis.circle", "gearshape",
            "wrench.and.screwdriver", "magnifyingglass", "scope", "cursorarrow", "hand.point.up.left",
            "lock", "lock.open", "key", "eye", "eye.slash", "info.circle", "questionmark.circle",
            "exclamationmark.triangle", "bell", "bell.slash", "pin", "mappin", "bookmark", "tag",
            "square.and.arrow.up", "square.and.arrow.down", "rectangle.and.pencil.and.ellipsis", "trash",
            "doc.on.clipboard", "list.bullet", "square.grid.2x2", "rectangle.grid.1x2", "sidebar.left"
        ]),
        (.files, [
            "doc", "doc.fill", "doc.text", "doc.richtext", "doc.badge.plus", "doc.on.doc",
            "doc.on.clipboard", "folder", "folder.fill", "folder.badge.plus", "tray", "tray.fill",
            "archivebox", "shippingbox", "externaldrive", "internaldrive", "opticaldiscdrive",
            "icloud", "icloud.and.arrow.up", "icloud.and.arrow.down", "link", "paperclip",
            "note.text", "calendar", "calendar.badge.plus", "clock", "timer", "printer", "scanner"
        ]),
        (.communication, [
            "envelope", "envelope.fill", "paperplane", "paperplane.fill", "bubble.left", "bubble.right",
            "bubble.left.and.bubble.right", "text.bubble", "captions.bubble", "phone", "phone.fill",
            "phone.arrow.up.right", "video", "video.fill", "mic", "mic.fill", "mic.slash",
            "antenna.radiowaves.left.and.right", "waveform", "waveform.circle", "at", "number",
            "quote.bubble", "person.crop.circle.badge.plus", "rectangle.3.group.bubble.left"
        ]),
        (.media, [
            "play", "play.fill", "pause", "pause.fill", "stop", "stop.fill", "backward", "forward",
            "backward.end", "forward.end", "gobackward.10", "goforward.10", "shuffle", "repeat",
            "speaker", "speaker.wave.1", "speaker.wave.2", "speaker.wave.3", "speaker.slash",
            "music.note", "music.note.list", "headphones", "radio", "tv", "film", "photo", "photo.on.rectangle",
            "camera", "camera.fill", "camera.aperture", "rectangle.on.rectangle", "airplayaudio",
            "airplayvideo", "play.rectangle", "play.square.stack", "record.circle"
        ]),
        (.devices, [
            "desktopcomputer", "display", "laptopcomputer", "macbook", "macpro.gen3", "macmini",
            "iphone", "iphone.gen3", "ipad", "applewatch", "visionpro", "keyboard", "magicmouse",
            "computermouse", "trackpad", "gamecontroller", "printer", "scanner", "server.rack",
            "externaldrive", "memorychip", "cpu", "network", "wifi", "wifi.slash", "battery.100",
            "battery.50", "power", "cable.connector", "hifispeaker", "homepod", "headphones"
        ]),
        (.shapes, [
            "circle", "circle.fill", "square", "square.fill", "triangle", "triangle.fill", "diamond",
            "diamond.fill", "hexagon", "hexagon.fill", "octagon", "octagon.fill", "capsule", "capsule.fill",
            "rectangle", "rectangle.fill", "oval", "oval.fill", "star", "star.fill", "heart", "heart.fill",
            "seal", "seal.fill", "shield", "shield.fill", "flag", "flag.fill", "checkmark.circle",
            "xmark.circle", "plus.circle", "minus.circle", "circle.dashed", "square.dashed", "scribble"
        ]),
        (.people, [
            "person", "person.fill", "person.circle", "person.crop.circle", "person.crop.square",
            "person.2", "person.2.fill", "person.3", "person.3.fill", "person.badge.plus", "person.badge.minus",
            "person.badge.key", "person.fill.checkmark", "person.fill.xmark", "figure.stand", "figure.walk",
            "figure.run", "figure.roll", "figure.hiking", "figure.strengthtraining.traditional",
            "figure.mind.and.body", "hand.raised", "hand.thumbsup", "hand.thumbsdown", "hands.clap",
            "face.smiling", "eyes", "ear", "brain.head.profile"
        ]),
        (.nature, [
            "leaf", "leaf.fill", "tree", "tree.fill", "flame", "flame.fill", "drop", "drop.fill",
            "snowflake", "sun.max", "sun.max.fill", "moon", "moon.fill", "cloud", "cloud.fill",
            "cloud.rain", "cloud.snow", "cloud.bolt", "wind", "tornado", "thermometer.medium",
            "pawprint", "pawprint.fill", "bird", "bird.fill", "fish", "fish.fill", "ladybug",
            "ant", "hare", "tortoise", "mountain.2", "water.waves", "globe.americas"
        ]),
        (.transport, [
            "car", "car.fill", "car.side", "suv.side", "bus", "bus.fill", "tram", "tram.fill",
            "bicycle", "scooter", "motorcycle", "airplane", "airplane.departure", "airplane.arrival",
            "ferry", "ferry.fill", "sailboat", "sailboat.fill", "truck.box", "box.truck",
            "fuelpump", "steeringwheel", "road.lanes", "trafficlight", "location", "location.fill",
            "map", "map.fill", "signpost.right", "figure.walk", "figure.wave", "car.ferry"
        ])
    ]
}
