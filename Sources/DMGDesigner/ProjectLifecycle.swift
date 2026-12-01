import AppKit
import DMGStudioCore
import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let dmgStudioProject = UTType(exportedAs: "com.stuffbucket.dmg-studio.project", conformingTo: .package)
}

@MainActor
@Observable
final class ProjectSession {
    var document: DesignDocument?
    var statusMessage: String?
    var isExporting = false

    private var lifecycleState: ProjectLifecycleState
    private var lastSavedConfiguration: DesignConfiguration?
    private let exportHistoryStore = ExportHistoryStore()
    private var finalizationInProgress = false
    private var finalizationWaiters: [(Bool) -> Void] = []
    weak var window: NSWindow?

    init(document: DesignDocument? = nil) {
        self.document = document
        lifecycleState = ProjectLifecycleState(isDirty: document?.isEdited == true)
    }

    var projectURL: URL? { lifecycleState.projectURL }
    var canSave: Bool { document != nil }
    var canRevert: Bool { document?.isEdited == true && projectURL != nil }
    /// The explicit command stays available so it can present a concrete prerequisite checklist.
    var canExport: Bool { document != nil && !isExporting }
    private var isBuildable: Bool { document?.exportPrerequisiteIssues.isEmpty == true && !isExporting }

    func beginNewProject(completion: @escaping (Bool) -> Void) {
        requestFinalization { [weak self] approved in
            guard let self, approved else { completion(false); return }
            self.document = nil
            self.lastSavedConfiguration = nil
            self.lifecycleState = ProjectLifecycleState()
            completion(true)
        }
    }

    func chooseAndOpen(completion: @escaping (Bool) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.dmgStudioProject, .json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.treatsFilePackagesAsDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { completion(false); return }
        requestReplacement(with: url, completion: completion)
    }

    func requestReplacement(with url: URL, completion: @escaping (Bool) -> Void) {
        requestFinalization { [weak self] approved in
            guard let self, approved else { completion(false); return }
            completion(self.open(url))
        }
    }

    @discardableResult
    func open(_ url: URL) -> Bool {
        do {
            let configuration: DesignConfiguration
            let openedProjectURL: URL?
            if url.pathExtension.lowercased() == ProjectArchive.packageExtension {
                configuration = try ProjectBridge.load(from: url)
                openedProjectURL = url.standardizedFileURL
            } else {
                configuration = try JSONDecoder().decode(DesignConfiguration.self, from: Data(contentsOf: url))
                openedProjectURL = nil
                statusMessage = "Imported the legacy JSON design. Save it to create a self-contained .dmgstudio project."
            }
            let target = DesignDocument(template: TemplateCatalog.templates[0])
            target.restore(configuration)
            target.projectName = configuration.projectName ?? url.deletingPathExtension().lastPathComponent
            target.isEdited = false
            document = target
            lastSavedConfiguration = configuration
            let history = openedProjectURL.flatMap(exportHistoryStore.load(for:))
            lifecycleState = ProjectLifecycleState(projectURL: openedProjectURL, isDirty: false, lastExport: history)
            if let openedProjectURL {
                NSDocumentController.shared.noteNewRecentDocumentURL(openedProjectURL)
            }
            return true
        } catch {
            showError(title: "The project could not be opened", error: error)
            return false
        }
    }

    @discardableResult
    func save() -> Bool {
        guard let document else { return false }
        if let projectURL { return save(document, to: projectURL) }
        return saveAs()
    }

    @discardableResult
    func saveAs() -> Bool {
        guard let document else { return false }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.dmgStudioProject]
        panel.allowsOtherFileTypes = false
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.canSelectHiddenExtension = true
        let base = document.projectName.trimmingCharacters(in: .whitespacesAndNewlines)
        panel.nameFieldStringValue = "\(base.isEmpty ? "Untitled" : base).\(ProjectArchive.packageExtension)"
        guard panel.runModal() == .OK, let selectedURL = panel.url else {
            lifecycleState.apply(.cancelled)
            return false
        }
        return save(document, to: enforcingExtension(ProjectArchive.packageExtension, on: selectedURL))
    }

    func revert() {
        guard canRevert else { return }
        let alert = NSAlert()
        alert.messageText = "Revert to the last saved version?"
        alert.informativeText = "Your unsaved changes will be discarded."
        alert.addButton(withTitle: "Revert")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if let projectURL { _ = open(projectURL) }
        else if let lastSavedConfiguration { document?.restore(lastSavedConfiguration) }
    }

    func closeWindow() {
        requestFinalization { [weak self] approved in
            guard approved, let self else { return }
            WindowLifecycleCoordinator.shared.closeApprovedWindow(for: self)
        }
    }

    func requestFinalization(completion: @escaping (Bool) -> Void) {
        finalizationWaiters.append(completion)
        guard !finalizationInProgress else { return }
        finalizationInProgress = true
        if isExporting {
            let alert = NSAlert()
            alert.messageText = "An export is still in progress"
            alert.informativeText = "Wait for the DMG export to finish before closing this project."
            alert.addButton(withTitle: "OK")
            alert.runModal()
            finishFinalization(false)
            return
        }
        resolveDirtyProject { [weak self] approved in
            guard let self else { return }
            guard approved else {
                self.finishFinalization(false)
                return
            }
            self.offerUpdatedExportIfNeeded { result in
                self.finishFinalization(result)
            }
        }
    }

    private func finishFinalization(_ approved: Bool) {
        finalizationInProgress = false
        let waiters = finalizationWaiters
        finalizationWaiters.removeAll()
        for waiter in waiters { waiter(approved) }
    }

    func exportDMG(completion: ((Bool) -> Void)? = nil) {
        guard let document, !isExporting else { completion?(false); return }
        let issues = document.exportPrerequisiteIssues
        guard issues.isEmpty, let appPath = document.sourceAppPath else {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "The DMG is not ready to export"
            alert.informativeText = "Complete the following before exporting:\n\n" + issues.map { "• \($0)" }.joined(separator: "\n")
            alert.addButton(withTitle: "OK")
            alert.runModal()
            completion?(false)
            return
        }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "dmg") ?? .data]
        panel.allowsOtherFileTypes = false
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.canSelectHiddenExtension = true
        panel.nameFieldStringValue = Self.dmgFilename(document.outputFilename)
        if !document.outputLocationPath.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: document.outputLocationPath, isDirectory: true)
        }
        guard panel.runModal() == .OK, let selectedURL = panel.url else {
            lifecycleState.apply(.cancelled)
            completion?(false)
            return
        }

        let outputURL = enforcingExtension("dmg", on: selectedURL)
        let reportsSuccess = completion == nil
        let completionCallback = completion.map(MainActorBoolCallback.init)
        let configuration = document.configuration
        let appURL = URL(fileURLWithPath: appPath)
        let previousExport = lifecycleState.lastExport
        isExporting = true
        if document.isEdited { lifecycleState.apply(.edited) }

        Task.detached(priority: .userInitiated) {
            do {
                let inputs = ExportInputs(
                    applicationFingerprint: try AppBundleFingerprint.compute(at: appURL),
                    buildInputFingerprint: try CanonicalFingerprint.sha256(of: configuration)
                )
                let inspection = ExistingDMGInspection.inspect(outputURL)
                await MainActor.run {
                    guard self.confirmOverwriteIfNeeded(
                        outputURL: outputURL,
                        inputs: inputs,
                        previousExport: previousExport,
                        inspection: inspection
                    ) else {
                        self.isExporting = false
                        self.lifecycleState.apply(.cancelled)
                        completionCallback?.call(false)
                        return
                    }
                    self.performExport(
                        configuration: configuration,
                        appURL: appURL,
                        outputURL: outputURL,
                        inputs: inputs,
                        reportsSuccess: reportsSuccess,
                        completion: completionCallback
                    )
                }
            } catch {
                await MainActor.run {
                    self.isExporting = false
                    self.lifecycleState.apply(.failed)
                    self.showError(title: "The DMG could not be prepared for export", error: error)
                    completionCallback?.call(false)
                }
            }
        }
    }

    private func performExport(
        configuration: DesignConfiguration,
        appURL: URL,
        outputURL: URL,
        inputs: ExportInputs,
        reportsSuccess: Bool,
        completion: MainActorBoolCallback?
    ) {
        Task.detached(priority: .userInitiated) {
            let manager = FileManager.default
            let temporaryRoot = manager.temporaryDirectory.appendingPathComponent("DMGStudioExport-\(UUID().uuidString)", isDirectory: true)
            let projectPackage = temporaryRoot.appendingPathComponent("Current.dmgstudio", isDirectory: true)
            let temporaryOutput = outputURL.deletingLastPathComponent()
                .appendingPathComponent(".\(outputURL.deletingPathExtension().lastPathComponent)-\(UUID().uuidString).dmg")
            defer {
                try? manager.removeItem(at: temporaryRoot)
                try? manager.removeItem(at: temporaryOutput)
            }
            do {
                try manager.createDirectory(at: temporaryRoot, withIntermediateDirectories: true)
                try await ProjectBridge.save(configuration, to: projectPackage, includeEditorAssets: false)
                try DMGBuilder().build(projectURL: projectPackage, outputURL: temporaryOutput, appOverrideURL: appURL)
                if manager.fileExists(atPath: outputURL.path) {
                    _ = try manager.replaceItemAt(outputURL, withItemAt: temporaryOutput)
                } else {
                    try manager.moveItem(at: temporaryOutput, to: outputURL)
                }
                let record = ExportRecord(
                    applicationFingerprint: inputs.applicationFingerprint,
                    buildInputFingerprint: inputs.buildInputFingerprint,
                    outputPath: outputURL.standardizedFileURL.path,
                    exportedAt: Date()
                )
                await MainActor.run {
                    self.isExporting = false
                    self.lifecycleState.apply(.exportSucceeded(record))
                    if let projectURL = self.projectURL {
                        try? self.exportHistoryStore.save(record, for: projectURL)
                    }
                    if reportsSuccess {
                        self.statusMessage = "Exported \(outputURL.lastPathComponent)."
                    }
                    completion?.call(true)
                }
            } catch {
                await MainActor.run {
                    self.isExporting = false
                    self.lifecycleState.apply(.failed)
                    self.showError(title: "The DMG could not be exported", error: error)
                    completion?.call(false)
                }
            }
        }
    }

    private func confirmOverwriteIfNeeded(
        outputURL: URL,
        inputs: ExportInputs,
        previousExport: ExportRecord?,
        inspection: ExistingDMGInspection
    ) -> Bool {
        guard FileManager.default.fileExists(atPath: outputURL.path) else { return true }
        if inspection.requiresStrongWarning {
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = "Replace a signed or notarized disk image?"
            alert.informativeText = inspection.warningDetail
                + "\n\nReplacing it will discard the existing signature or notarization metadata. DMG Studio creates an unsigned, unnotarized replacement."
            alert.addButton(withTitle: "Replace")
            alert.addButton(withTitle: "Cancel")
            return alert.runModal() == .alertFirstButtonReturn
        }

        let isUnchangedRepeat = previousExport.map {
            $0.applicationFingerprint == inputs.applicationFingerprint
                && $0.buildInputFingerprint == inputs.buildInputFingerprint
                && URL(fileURLWithPath: $0.outputPath).standardizedFileURL == outputURL.standardizedFileURL
        } ?? false
        guard isUnchangedRepeat else { return true }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Replace the unchanged DMG export?"
        alert.informativeText = "The selected application and project build inputs are unchanged since the last successful export to this location."
        alert.addButton(withTitle: "Replace")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func resolveDirtyProject(completion: @escaping (Bool) -> Void) {
        guard document?.isEdited == true else { completion(true); return }
        let alert = NSAlert()
        alert.messageText = "Do you want to save the changes to this project?"
        alert.informativeText = "Saving updates only the DMG Studio project. DMG export is offered separately."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don’t Save")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn: completion(save())
        case .alertSecondButtonReturn: completion(true)
        default:
            lifecycleState.apply(.cancelled)
            completion(false)
        }
    }

    private func offerUpdatedExportIfNeeded(completion: @escaping (Bool) -> Void) {
        guard let document, isBuildable, let appPath = document.sourceAppPath else { completion(true); return }
        let configuration = document.configuration
        let lastExport = lifecycleState.lastExport
        let appURL = URL(fileURLWithPath: appPath)
        let completionCallback = MainActorBoolCallback(completion)
        Task.detached(priority: .userInitiated) {
            let inputs: ExportInputs?
            do {
                inputs = ExportInputs(
                    applicationFingerprint: try AppBundleFingerprint.compute(at: appURL),
                    buildInputFingerprint: try CanonicalFingerprint.sha256(of: configuration)
                )
            } catch {
                inputs = nil
            }
            await MainActor.run {
                guard let inputs else { completionCallback.call(true); return }
                let freshness = ExportFreshness.evaluate(current: inputs, lastExport: lastExport)
                guard freshness != .current else { completionCallback.call(true); return }
                let alert = NSAlert()
                alert.messageText = "Export an up-to-date DMG before closing?"
                switch freshness {
                case .neverExported:
                    alert.informativeText = "This project has not been exported successfully. Exporting is optional and does not save or rename the project."
                case .applicationChanged:
                    alert.informativeText = "The selected application has changed since the last successful export. Exporting is optional and separate from saving."
                case .buildInputsChanged:
                    alert.informativeText = "The project’s design or build settings have changed since the last successful export. Exporting is optional and separate from saving."
                case .current:
                    break
                }
                alert.addButton(withTitle: "Export Updated DMG…")
                alert.addButton(withTitle: "Don’t Export")
                alert.addButton(withTitle: "Cancel")
                switch alert.runModal() {
                case .alertFirstButtonReturn:
                    self.exportDMG { result in completionCallback.call(result) }
                case .alertSecondButtonReturn:
                    completionCallback.call(true)
                default:
                    self.lifecycleState.apply(.cancelled)
                    completionCallback.call(false)
                }
            }
        }
    }

    private func save(_ document: DesignDocument, to url: URL) -> Bool {
        do {
            let configuration = document.configuration
            try ProjectBridge.save(configuration, to: url)
            lifecycleState.apply(.saveSucceeded(url.standardizedFileURL))
            lastSavedConfiguration = configuration
            document.isEdited = false
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
            if let record = lifecycleState.lastExport {
                try? exportHistoryStore.save(record, for: url)
            }
            return true
        } catch {
            lifecycleState.apply(.failed)
            showError(title: "The project could not be saved", error: error)
            return false
        }
    }

    private func enforcingExtension(_ pathExtension: String, on url: URL) -> URL {
        guard url.pathExtension.lowercased() != pathExtension.lowercased() else { return url }
        return url.deletingPathExtension().appendingPathExtension(pathExtension)
    }

    private static func dmgFilename(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? "Disk Image" : trimmed
        return base.lowercased().hasSuffix(".dmg") ? base : "\(base).dmg"
    }

    private func showError(title: String, error: Error) {
        showError(title: title, detail: error.localizedDescription)
    }

    private func showError(title: String, detail: String) {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}

private final class MainActorBoolCallback: @unchecked Sendable {
    nonisolated(unsafe) private let body: (Bool) -> Void

    init(_ body: @escaping (Bool) -> Void) {
        self.body = body
    }

    @MainActor
    func call(_ value: Bool) {
        body(value)
    }
}

private struct ExistingDMGInspection: Sendable {
    var isCodeSigned: Bool
    var hasStapledNotarizationTicket: Bool
    var gatekeeperReportsNotarized: Bool

    var requiresStrongWarning: Bool {
        isCodeSigned || hasStapledNotarizationTicket || gatekeeperReportsNotarized
    }

    var warningDetail: String {
        var details: [String] = []
        if isCodeSigned { details.append("The existing DMG has a signature that codesign verifies.") }
        if hasStapledNotarizationTicket {
            details.append("Stapler validation found a valid notarization ticket.")
        } else if gatekeeperReportsNotarized {
            details.append("Gatekeeper reports the existing DMG as notarized.")
        } else if isCodeSigned {
            details.append("Its notarization status could not be determined conclusively from stapler and Gatekeeper metadata.")
        }
        return details.joined(separator: " ")
    }

    static func inspect(_ url: URL) -> ExistingDMGInspection {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return ExistingDMGInspection(isCodeSigned: false, hasStapledNotarizationTicket: false, gatekeeperReportsNotarized: false)
        }
        let codesign = run(URL(fileURLWithPath: "/usr/bin/codesign"), ["--verify", "--verbose=2", url.path])
        let stapler = run(URL(fileURLWithPath: "/usr/bin/xcrun"), ["stapler", "validate", url.path])
        let gatekeeper = run(
            URL(fileURLWithPath: "/usr/sbin/spctl"),
            ["--assess", "--type", "open", "--verbose=2", url.path]
        )
        return ExistingDMGInspection(
            isCodeSigned: codesign.status == 0,
            hasStapledNotarizationTicket: stapler.status == 0,
            gatekeeperReportsNotarized: gatekeeper.status == 0 && gatekeeper.output.localizedCaseInsensitiveContains("notarized")
        )
    }

    private static func run(_ executable: URL, _ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process()
        let output = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = output
        do {
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(decoding: data, as: UTF8.self))
        } catch {
            return (-1, error.localizedDescription)
        }
    }
}

private struct ExportHistoryStore {
    private let fileManager = FileManager.default

    func load(for projectURL: URL) -> ExportRecord? {
        guard let data = try? Data(contentsOf: historyURL(for: projectURL)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let record = try? decoder.decode(ExportRecord.self, from: data),
              record.version == ExportRecord.currentVersion else { return nil }
        return record
    }

    func save(_ record: ExportRecord, for projectURL: URL) throws {
        let destination = historyURL(for: projectURL)
        try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(record).write(to: destination, options: .atomic)
    }

    private func historyURL(for projectURL: URL) -> URL {
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        let identity = CanonicalFingerprint.sha256(of: Data(projectURL.standardizedFileURL.path.utf8))
        return support
            .appendingPathComponent("DMG Studio/Export History", isDirectory: true)
            .appendingPathComponent("\(identity).json", isDirectory: false)
    }
}

@MainActor
private enum FinderBackgroundRenderer {
    @MainActor
    static func pngData(for configuration: DesignConfiguration) throws -> Data {
        guard configuration.canvasWidth.isFinite, configuration.canvasWidth > 0,
              configuration.canvasHeight.isFinite, configuration.canvasHeight > 0,
              configuration.canvasWidth * configuration.canvasHeight <= 4_194_304 else {
            throw DMGBuilderError.unsupported("Finder window dimensions must be positive and no larger than 4,194,304 square pixels")
        }
        let renderer = ImageRenderer(content: FinderBackgroundExportView(configuration: configuration))
        renderer.scale = 2
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else {
            throw DMGBuilderError.unsupported("the Finder background could not be rendered")
        }
        return png
    }
}

private struct FinderBackgroundExportView: View {
    let configuration: DesignConfiguration

    private var backgroundImage: NSImage? {
        configuration.backgroundAssetPath.flatMap(NSImage.init(contentsOfFile:))
    }

    private var artworkBackToFront: [CanvasItem] {
        let artwork = configuration.items.filter(\.kind.isArtwork)
        let lookup = Dictionary(uniqueKeysWithValues: artwork.map { ($0.id, $0) })
        if let layerTree = configuration.layerTree {
            return layerTree.leavesBackToFront.compactMap { leaf in
                guard case .layer(let id) = leaf,
                      let item = lookup[id],
                      layerTree.isEffectivelyVisible(id, isLayerVisible: { lookup[$0]?.isVisible ?? true }) else {
                    return nil
                }
                return item
            }
        }
        return artwork.enumerated()
            .sorted { lhs, rhs in
                lhs.element.zIndex == rhs.element.zIndex
                    ? lhs.offset < rhs.offset
                    : lhs.element.zIndex < rhs.element.zIndex
            }
            .map(\.element)
    }

    private var generatedPaintRenderer: GeneratedPaintRenderer {
        let style = configuration.style
        let accent = configuration.accentHex
        let volumeName = configuration.volumeName
        let showInstruction = configuration.showInstruction
        return GeneratedPaintRenderer { paint, size in
            guard paint.generator == .finderTemplate else { return nil }
            return AnyView(
                FinderBackgroundView(
                    style: paint.templateStyle ?? style,
                    accentHex: paint.templateAccentHex ?? accent,
                    volumeName: volumeName,
                    canvasWidth: size.width,
                    canvasHeight: size.height,
                    showGrain: false,
                    showInstruction: showInstruction,
                    customImage: nil,
                    imageScaleMode: .fill,
                    source: .template,
                    colorHex: "FFFFFF",
                    gradientID: ArtboardGradient.defaultID,
                    webURL: ""
                )
            )
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.white

            if configuration.backgroundVisible ?? true {
                if let fills = configuration.finderBackgroundFills {
                    FillStackView(stack: fills)
                        .environment(\.paintRenderQuality, .final)
                        .environment(\.generatedPaintRenderer, generatedPaintRenderer.withFallback(.builtIn))
                        .frame(width: configuration.canvasWidth, height: configuration.canvasHeight)
                        .opacity(min(1, max(0, configuration.backgroundOpacity ?? 1)))
                } else {
                    FinderBackgroundView(
                        style: configuration.style,
                        accentHex: configuration.accentHex,
                        volumeName: configuration.volumeName,
                        canvasWidth: configuration.canvasWidth,
                        canvasHeight: configuration.canvasHeight,
                        showGrain: configuration.showGrain,
                        showInstruction: configuration.showInstruction,
                        customImage: backgroundImage,
                        imageScaleMode: configuration.backgroundScaleMode,
                        source: configuration.artboardSource,
                        colorHex: configuration.artboardColorHex,
                        gradientID: configuration.artboardGradientID ?? ArtboardGradient.defaultID,
                        webURL: configuration.webBackgroundURL
                    )
                    .opacity(min(1, max(0, configuration.backgroundOpacity ?? 1)))
                }
            }

            if !configuration.items.contains(where: { $0.templateRole == .installArrow }),
               configuration.arrowVisible ?? true,
               configuration.arrowStyle != .none {
                InstallArrowView(
                    style: configuration.arrowStyle,
                    color: Color(hex: configuration.arrowColorHex),
                    lineWidth: configuration.arrowWidth
                )
                    .padding(8)
                    .frame(width: configuration.arrowCanvasWidth + 16, height: configuration.arrowCanvasHeight + 16)
                    .position(x: configuration.arrowX, y: configuration.arrowY)
                    .opacity(configuration.arrowOpacity ?? 1)
                    .blendMode((configuration.arrowBlendMode ?? .normal).swiftUIValue)
            }

            ForEach(artworkBackToFront) { item in
                let itemWidth = max(item.width, 24) + 12
                let itemHeight = max(item.height, 24) + 12
                InstallerItemView(
                    item: item,
                    size: configuration.iconSize,
                    textSize: configuration.textSize,
                    isSelected: false,
                    isHovered: false,
                    appIcon: artworkImage(for: item),
                    backgroundHex: effectiveBackgroundHex(for: item)
                )
                .frame(width: itemWidth, height: itemHeight)
                .compositingGroup()
                .position(x: item.x, y: item.y)
                .blendMode(item.blendMode.swiftUIValue)
            }
        }
        .frame(width: configuration.canvasWidth, height: configuration.canvasHeight)
        .clipped()
    }

    private func artworkImage(for item: CanvasItem) -> NSImage? {
        (item.customIconPath ?? item.sourcePath).flatMap(NSImage.init(contentsOfFile:))
    }

    private func effectiveBackgroundHex(for item: CanvasItem) -> String {
        guard configuration.backgroundVisible ?? true else { return "FFFFFF" }
        let backgroundHex: String
        if configuration.artboardSource == .image || configuration.artboardSource == .desktop,
           let sampled = backgroundImage?.sampledHex(
               normalizedX: item.x / max(configuration.canvasWidth, 1),
               normalizedY: item.y / max(configuration.canvasHeight, 1)
           ) {
            backgroundHex = sampled
        } else {
            backgroundHex = FinderBackgroundContrast.approximateHex(
                source: configuration.artboardSource,
                style: configuration.style,
                colorHex: configuration.artboardColorHex,
                gradientID: configuration.artboardGradientID ?? ArtboardGradient.defaultID,
                x: item.x,
                y: item.y,
                width: configuration.canvasWidth,
                height: configuration.canvasHeight
            )
        }
        return AccessibleContrast.blendedHex(
            foregroundHex: backgroundHex,
            over: "FFFFFF",
            alpha: configuration.backgroundOpacity ?? 1
        )
    }
}

@MainActor
enum ProjectBridge {
    static func save(
        _ sourceConfiguration: DesignConfiguration,
        to packageURL: URL,
        includeEditorAssets: Bool = true
    ) throws {
        var configuration = sourceConfiguration
        var assets: [ProjectManifest.Asset] = []
        var copies: [AssetCopy] = []
        var embeddedBySource: [String: String] = [:]

        let renderedBackgroundData = try FinderBackgroundRenderer.pngData(for: sourceConfiguration)
        let renderedRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("DMGStudioBackground-\(UUID().uuidString)", isDirectory: true)
        let renderedBackgroundURL = renderedRoot.appendingPathComponent("background.png")
        try FileManager.default.createDirectory(at: renderedRoot, withIntermediateDirectories: true)
        try renderedBackgroundData.write(to: renderedBackgroundURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: renderedRoot) }
        let renderedBackgroundPath = "Assets/Background/Rendered/background.png"
        assets.append(.init(
            id: "rendered-finder-background",
            role: .background,
            path: renderedBackgroundPath,
            originalFilename: "background.png"
        ))
        copies.append(.init(sourceURL: renderedBackgroundURL, relativePath: renderedBackgroundPath))

        func embed(_ path: String, role: ProjectManifest.Asset.Role, stableID: String, directory: String) throws -> String {
            if let existing = embeddedBySource["\(role.rawValue):\(path)"] { return existing }
            let source = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: source.path) else { throw ProjectArchiveError.missingAsset(path) }
            let filename = sanitizedFilename(source.lastPathComponent)
            let relative = "Assets/\(directory)/\(stableID)/\(filename)"
            assets.append(.init(id: stableID, role: role, path: relative, originalFilename: source.lastPathComponent))
            copies.append(.init(sourceURL: source, relativePath: relative))
            embeddedBySource["\(role.rawValue):\(path)"] = relative
            return relative
        }

        if let path = configuration.backgroundAssetPath {
            configuration.backgroundAssetPath = try embed(
                path,
                role: .background,
                stableID: "background",
                directory: "Background"
            )
        }
        if includeEditorAssets, let path = configuration.workspaceArtboardAssetPath {
            configuration.workspaceArtboardAssetPath = try embed(
                path,
                role: .workspaceArtboard,
                stableID: "workspace-artboard",
                directory: "Editor/WorkspaceArtboard"
            )
        } else if !includeEditorAssets {
            configuration.workspaceArtboardAssetPath = nil
        }

        var itemContentReferences: [UUID: String] = [:]
        var itemIconReferences: [UUID: String] = [:]
        for index in configuration.items.indices {
            let item = configuration.items[index]
            if let path = item.customIconPath {
                let isArtwork = item.kind.isArtwork
                let relative = try embed(
                    path,
                    role: isArtwork ? .background : .itemIcon,
                    stableID: item.id.uuidString,
                    directory: isArtwork ? "Paints/LegacyArtwork" : "ItemIcons"
                )
                configuration.items[index].customIconPath = relative
                if !isArtwork { itemIconReferences[item.id] = relative }
            }
            if let path = item.sourcePath, item.kind != .application, item.kind != .applicationsLink, item.kind != .symlink {
                let relative = try embed(path, role: .content, stableID: item.id.uuidString, directory: "Content")
                configuration.items[index].sourcePath = relative
                itemContentReferences[item.id] = relative
            }
        }

        func embedPaintStack(_ stack: inout PaintStack, role: ProjectManifest.Asset.Role, directory: String) throws {
            try stack.rewriteAssetPaths { reference in
                try embed(
                    reference.path,
                    role: role,
                    stableID: reference.assetID.uuidString,
                    directory: directory
                )
            }
        }

        if var fills = configuration.finderBackgroundFills {
            try embedPaintStack(&fills, role: .background, directory: "Paints/FinderBackground")
            configuration.finderBackgroundFills = fills
        }
        if includeEditorAssets, var fills = configuration.workspaceArtboardFills {
            try embedPaintStack(&fills, role: .workspaceArtboard, directory: "Editor/Paints/Workspace")
            configuration.workspaceArtboardFills = fills
        } else if !includeEditorAssets {
            configuration.workspaceArtboardFills = nil
        }
        for index in configuration.items.indices {
            if var fills = configuration.items[index].fills {
                try embedPaintStack(&fills, role: .background, directory: "Paints/Items")
                configuration.items[index].fills = fills
            }
            if var stroke = configuration.items[index].stroke {
                try embedPaintStack(&stroke.paints, role: .background, directory: "Paints/Strokes")
                configuration.items[index].stroke = stroke
            }
        }

        var volumeIconRule: ProjectManifest.IconRule = .system
        switch configuration.volumeIconTreatment ?? .systemDisk {
        case .systemDisk: break
        case .application: volumeIconRule = .applicationBundle
        case .custom:
            if let path = configuration.customVolumeIconPath {
                let relative = try embed(path, role: .volumeIcon, stableID: "volume-icon", directory: "VolumeIcon")
                configuration.customVolumeIconPath = relative
                volumeIconRule = .asset(path: relative)
            }
        }

        let designData = try JSONEncoder().encode(configuration)
        let design = try JSONDecoder().decode(JSONValue.self, from: designData)
        let sourceAppPath = sourceConfiguration.sourceAppPath
        let bundleName = sourceAppPath.map { URL(fileURLWithPath: $0).lastPathComponent }
        let itemLookup = Dictionary(uniqueKeysWithValues: sourceConfiguration.items.map { ($0.id, $0) })
        let visibleFinderItems = sourceConfiguration.items.filter { item in
            guard item.isVisible else { return false }
            guard let tree = sourceConfiguration.layerTree else { return true }
            return tree.isEffectivelyVisible(item.id, isLayerVisible: { itemLookup[$0]?.isVisible ?? true })
        }
        let finderItems: [ProjectManifest.Item] = visibleFinderItems.compactMap { item in
            let source: ProjectManifest.Item.Source
            let kind: ProjectManifest.Item.Kind
            let name: String
            switch item.kind {
            case .application:
                kind = .application
                source = .applicationRule
                name = bundleName ?? (item.label.hasSuffix(".app") ? item.label : "\(item.label).app")
            case .applicationsLink:
                kind = .applicationsLink
                source = .applicationsDirectory
                name = "Applications"
            case .file:
                guard let relative = itemContentReferences[item.id] else { return nil }
                kind = .file; source = .asset(path: relative)
                name = URL(fileURLWithPath: item.sourcePath ?? item.label).lastPathComponent
            case .folder:
                guard let relative = itemContentReferences[item.id] else { return nil }
                kind = .folder; source = .asset(path: relative)
                name = URL(fileURLWithPath: item.sourcePath ?? item.label).lastPathComponent
            case .symlink:
                guard let destination = item.sourcePath else { return nil }
                kind = .symlink; source = .symbolicLink(destination: destination); name = item.label
            case .image, .text, .symbol, .shape, .path: return nil
            }
            let icon: ProjectManifest.IconRule
            if let relative = itemIconReferences[item.id] { icon = .asset(path: relative) }
            else if item.kind == .application { icon = .applicationBundle }
            else { icon = .system }
            return .init(id: item.id.uuidString, kind: kind, name: name, x: item.x, y: item.y, source: source, icon: icon)
        }

        let background: ProjectManifest.Background = .asset(path: renderedBackgroundPath)
        let format = mapFormat(sourceConfiguration.diskImageFormat ?? .compressedReadOnly)
        let compression = format == .compressedReadOnly ? mapCompression(sourceConfiguration.diskImageCompression ?? .zlib) : nil
        let projectName = (sourceConfiguration.projectName ?? sourceConfiguration.name)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let volumeName = sourceConfiguration.volumeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let configuredOutputFilename = sourceConfiguration.outputFilename?.trimmingCharacters(in: .whitespacesAndNewlines)
        let manifestVolumeName = volumeName.isEmpty ? "Untitled" : volumeName
        let manifest = ProjectManifest(
            project: .init(name: projectName.isEmpty ? "Untitled" : projectName),
            application: .init(path: sourceAppPath, expectedBundleName: bundleName),
            diskImage: .init(
                volumeName: manifestVolumeName,
                outputFilename: configuredOutputFilename.flatMap { $0.isEmpty ? nil : $0 }
                    ?? DesignDocument.defaultOutputFilename(for: manifestVolumeName),
                filesystem: sourceConfiguration.diskFilesystem == .hfsPlus ? .hfsPlus : .apfs,
                format: format,
                compression: compression,
                volumeIcon: volumeIconRule
            ),
            finder: .init(
                window: .init(width: sourceConfiguration.canvasWidth, height: sourceConfiguration.canvasHeight),
                iconSize: sourceConfiguration.iconSize,
                textSize: sourceConfiguration.textSize,
                background: background,
                items: finderItems
            ),
            assets: assets,
            design: design
        )
        try ProjectArchive.write(manifest, assets: copies, to: packageURL)
    }

    static func load(from packageURL: URL) throws -> DesignConfiguration {
        let manifest = try ProjectArchive.load(from: packageURL)
        let designData = try JSONEncoder().encode(manifest.design)
        var configuration = try JSONDecoder().decode(DesignConfiguration.self, from: designData)
        if let path = configuration.backgroundAssetPath { configuration.backgroundAssetPath = try absolute(path, in: packageURL) }
        if let path = configuration.workspaceArtboardAssetPath { configuration.workspaceArtboardAssetPath = try absolute(path, in: packageURL) }
        if let path = configuration.customVolumeIconPath { configuration.customVolumeIconPath = try absolute(path, in: packageURL) }

        func restorePaintStack(_ stack: inout PaintStack) throws {
            try stack.rewriteAssetPaths { reference in
                try absolute(reference.path, in: packageURL)
            }
        }
        if var fills = configuration.finderBackgroundFills {
            try restorePaintStack(&fills)
            configuration.finderBackgroundFills = fills
        }
        if var fills = configuration.workspaceArtboardFills {
            try restorePaintStack(&fills)
            configuration.workspaceArtboardFills = fills
        }

        for index in configuration.items.indices {
            if let path = configuration.items[index].customIconPath {
                configuration.items[index].customIconPath = try absolute(path, in: packageURL)
            }
            if let path = configuration.items[index].sourcePath,
               configuration.items[index].kind != .application,
               configuration.items[index].kind != .symlink {
                configuration.items[index].sourcePath = try absolute(path, in: packageURL)
            }
            if var fills = configuration.items[index].fills {
                try restorePaintStack(&fills)
                configuration.items[index].fills = fills
            }
            if var stroke = configuration.items[index].stroke {
                try restorePaintStack(&stroke.paints)
                configuration.items[index].stroke = stroke
            }
        }
        return configuration
    }

    private static func absolute(_ relative: String, in packageURL: URL) throws -> String {
        try ProjectArchive.assetURL(for: relative, in: packageURL).path
    }

    private static func sanitizedFilename(_ value: String) -> String {
        let result = value.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return result.isEmpty ? "Asset" : result
    }

    private static func mapFormat(_ value: DiskImageFormat) -> ProjectManifest.Format {
        switch value {
        case .compressedReadOnly: .compressedReadOnly
        case .readOnly: .readOnly
        case .readWrite: .readWrite
        }
    }

    private static func mapCompression(_ value: DiskImageCompression) -> ProjectManifest.Compression {
        switch value {
        case .zlib: .zlib
        case .lzfse: .lzfse
        case .bzip2: .bzip2
        }
    }
}

struct ProjectCommandActions {
    var newProject: () -> Void
    var openProject: () -> Void
    var openRecent: (URL) -> Void
    var save: () -> Void
    var saveAs: () -> Void
    var revert: () -> Void
    var close: () -> Void
    var exportDMG: () -> Void
    var canSave: Bool
    var canRevert: Bool
    var canExport: Bool
}

private struct ProjectCommandActionsKey: FocusedValueKey {
    typealias Value = ProjectCommandActions
}

extension FocusedValues {
    var projectCommandActions: ProjectCommandActions? {
        get { self[ProjectCommandActionsKey.self] }
        set { self[ProjectCommandActionsKey.self] = newValue }
    }
}
