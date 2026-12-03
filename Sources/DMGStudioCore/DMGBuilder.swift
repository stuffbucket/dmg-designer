import AppKit
import Foundation

public enum DMGBuilderError: LocalizedError {
    case missingApplication
    case invalidApplication(String)
    case unsupported(String)
    case toolFailed(tool: String, status: Int32, message: String)
    case finderAutomationDenied
    case finderAutomationConsentRequired
    case attachmentFailed
    case outputExists(String)

    public var errorDescription: String? {
        switch self {
        case .missingApplication: "No application source is available. Attach an app in the project or pass --app <path>."
        case .invalidApplication(let path): "The application source is not a readable .app bundle: \(path)"
        case .unsupported(let reason): "This project uses an unsupported build option: \(reason)"
        case .toolFailed(let tool, let status, let message): "\(tool) failed (exit \(status)): \(message)"
        case .finderAutomationDenied:
            "Finder access was denied. Enable Finder for DMG Studio in System Settings → Privacy & Security → Automation, then retry."
        case .finderAutomationConsentRequired:
            "Finder access requires approval. Allow DMG Studio to control Finder, or enable it in System Settings → Privacy & Security → Automation."
        case .attachmentFailed: "hdiutil attached the work image but did not return a mount point and device."
        case .outputExists(let path): "The output already exists: \(path)"
        }
    }

    static func finderAutomationFailure(from message: String) -> DMGBuilderError? {
        if message.contains("(-1743)") { return .finderAutomationDenied }
        if message.contains("(-1744)") { return .finderAutomationConsentRequired }
        return nil
    }
}

public struct DMGBuildPlan: Equatable, Sendable {
    public var filesystemArgument: String
    public var finalFormatArgument: String
    public var imageKeyArguments: [String]

    public init(manifest: ProjectManifest) throws {
        filesystemArgument = manifest.diskImage.filesystem == .apfs ? "APFS" : "HFS+"
        switch manifest.diskImage.format {
        case .readWrite:
            guard manifest.diskImage.compression == nil else { throw DMGBuilderError.unsupported("compression on a read/write image") }
            finalFormatArgument = "UDRW"
            imageKeyArguments = []
        case .readOnly:
            guard manifest.diskImage.compression == nil else { throw DMGBuilderError.unsupported("compression on an uncompressed read-only image") }
            finalFormatArgument = "UDRO"
            imageKeyArguments = []
        case .compressedReadOnly:
            guard let compression = manifest.diskImage.compression else { throw DMGBuilderError.unsupported("a compressed image without a compression algorithm") }
            switch compression {
            case .zlib:
                finalFormatArgument = "UDZO"
                imageKeyArguments = ["-imagekey", "zlib-level=9"]
            case .lzfse:
                finalFormatArgument = "ULFO"
                imageKeyArguments = []
            case .bzip2:
                finalFormatArgument = "UDBZ"
                imageKeyArguments = []
            }
        }
    }
}

public final class DMGBuilder {
    public typealias Progress = (String) -> Void

    private let fileManager: FileManager
    private let hdiutilURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
    private let osascriptURL = URL(fileURLWithPath: "/usr/bin/osascript")

    public init(fileManager: FileManager = .default) { self.fileManager = fileManager }

    public func build(projectURL: URL, outputURL: URL, appOverrideURL: URL? = nil, progress: Progress = { _ in }) throws {
        let manifest = try ProjectArchive.load(from: projectURL)
        try build(manifest: manifest, projectURL: projectURL, outputURL: outputURL, appOverrideURL: appOverrideURL, progress: progress)
    }

    public func build(manifest: ProjectManifest, projectURL: URL, outputURL: URL, appOverrideURL: URL? = nil, progress: Progress = { _ in }) throws {
        try ProjectArchive.validate(manifest, packageURL: projectURL)
        let plan = try DMGBuildPlan(manifest: manifest)
        guard !fileManager.fileExists(atPath: outputURL.path) else { throw DMGBuilderError.outputExists(outputURL.path) }

        let appURL = try applicationURL(manifest: manifest, override: appOverrideURL)
        try validateUnsupportedIconOverrides(manifest)
        progress("Checking Finder access")
        try requireFinderAutomation()

        let temporaryRoot = fileManager.temporaryDirectory.appendingPathComponent("DMGStudioBuild-\(UUID().uuidString)", isDirectory: true)
        let stagingURL = temporaryRoot.appendingPathComponent("staging", isDirectory: true)
        let workImageURL = temporaryRoot.appendingPathComponent("work.dmg")
        try fileManager.createDirectory(at: stagingURL, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: temporaryRoot) }

        progress("Staging contents")
        let positions = try stageContents(manifest: manifest, projectURL: projectURL, appURL: appURL, stagingURL: stagingURL)
        let backgroundName = try stageBackground(manifest: manifest, projectURL: projectURL, stagingURL: stagingURL)
        try stageVolumeIcon(manifest: manifest, projectURL: projectURL, appURL: appURL, stagingURL: stagingURL)

        progress("Creating writable disk image")
        _ = try run(hdiutilURL, [
            "create", "-quiet", "-srcfolder", stagingURL.path,
            "-volname", manifest.diskImage.volumeName,
            "-fs", plan.filesystemArgument,
            "-format", "UDRW", "-ov", workImageURL.path
        ])

        var attachedDevice: String?
        do {
            progress("Applying Finder layout")
            let attachment = try attach(workImageURL)
            attachedDevice = attachment.device
            try hideSupportFiles(mountURL: attachment.mountURL)
            try configureFinder(
                mountURL: attachment.mountURL,
                manifest: manifest,
                backgroundName: backgroundName,
                positions: positions
            )
            try applyVolumeIconIfNeeded(manifest: manifest, mountURL: attachment.mountURL)
            _ = try run(hdiutilURL, ["detach", attachment.device, "-quiet"])
            attachedDevice = nil
        } catch {
            if let attachedDevice { _ = try? run(hdiutilURL, ["detach", attachedDevice, "-force", "-quiet"]) }
            throw error
        }

        try fileManager.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if plan.finalFormatArgument == "UDRW" {
            try fileManager.moveItem(at: workImageURL, to: outputURL)
        } else {
            progress("Converting final disk image")
            var arguments = ["convert", workImageURL.path, "-quiet", "-format", plan.finalFormatArgument]
            arguments += plan.imageKeyArguments
            arguments += ["-o", outputURL.path]
            _ = try run(hdiutilURL, arguments)
        }
        progress("Built \(outputURL.path)")
    }

    private func applicationURL(manifest: ProjectManifest, override: URL?) throws -> URL {
        let url = override ?? manifest.application.path.map { URL(fileURLWithPath: $0) }
        guard let url else { throw DMGBuilderError.missingApplication }
        var isDirectory: ObjCBool = false
        guard url.pathExtension.lowercased() == "app",
              fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory),
              isDirectory.boolValue,
              Bundle(url: url) != nil else {
            throw DMGBuilderError.invalidApplication(url.path)
        }
        return url
    }

    private func validateUnsupportedIconOverrides(_ manifest: ProjectManifest) throws {
        if manifest.finder.items.contains(where: {
            if case .asset = $0.icon { return true }
            return false
        }) {
            throw DMGBuilderError.unsupported("custom per-item Finder icons (the assets are preserved, but applying them could invalidate an app signature)")
        }
    }

    private func stageContents(manifest: ProjectManifest, projectURL: URL, appURL: URL, stagingURL: URL) throws -> [(String, Double, Double)] {
        var positions: [(String, Double, Double)] = []
        var usedNames = Set<String>()
        for item in manifest.finder.items {
            let name = safeTopLevelName(item.name)
            guard usedNames.insert(name).inserted else { throw DMGBuilderError.unsupported("duplicate Finder item name “\(name)”") }
            let destination = stagingURL.appendingPathComponent(name)
            switch item.source {
            case .applicationRule:
                try fileManager.copyItem(at: appURL, to: destination)
            case .applicationsDirectory:
                try fileManager.createSymbolicLink(atPath: destination.path, withDestinationPath: "/Applications")
            case .asset(let path):
                try fileManager.copyItem(at: ProjectArchive.assetURL(for: path, in: projectURL), to: destination)
            case .symbolicLink(let target):
                guard target.hasPrefix("/") else { throw DMGBuilderError.unsupported("relative symbolic-link destinations") }
                try fileManager.createSymbolicLink(atPath: destination.path, withDestinationPath: target)
            }
            positions.append((name, item.x, item.y))
        }
        return positions
    }

    private func stageBackground(manifest: ProjectManifest, projectURL: URL, stagingURL: URL) throws -> String {
        let directory = stagingURL.appendingPathComponent(".background", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = "background.png"
        let destination = directory.appendingPathComponent(name)
        let size = NSSize(width: manifest.finder.window.width, height: manifest.finder.window.height)
        let image: NSImage
        switch manifest.finder.background {
        case .color(let hex): image = solidImage(hex: hex, size: size)
        case .asset(let path):
            let source = try ProjectArchive.assetURL(for: path, in: projectURL)
            guard let loaded = NSImage(contentsOf: source) else { throw DMGBuilderError.unsupported("background asset \(path) cannot be rendered as an image") }
            image = fittedImage(loaded, size: size)
        }
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else {
            throw DMGBuilderError.unsupported("background rendering failed")
        }
        try png.write(to: destination, options: .atomic)
        return name
    }

    private func stageVolumeIcon(manifest: ProjectManifest, projectURL: URL, appURL: URL, stagingURL: URL) throws {
        let source: URL?
        switch manifest.diskImage.volumeIcon {
        case .system: return
        case .asset(let path): source = try ProjectArchive.assetURL(for: path, in: projectURL)
        case .applicationBundle: source = applicationIconURL(appURL)
        }
        guard let source else { throw DMGBuilderError.unsupported("the current application bundle has no extractable ICNS icon") }
        guard source.pathExtension.lowercased() == "icns" else {
            throw DMGBuilderError.unsupported("volume icons currently require ICNS artwork")
        }
        try fileManager.copyItem(at: source, to: stagingURL.appendingPathComponent(".VolumeIcon.icns"))
    }

    private func applicationIconURL(_ appURL: URL) -> URL? {
        guard let bundle = Bundle(url: appURL),
              let resources = bundle.resourceURL,
              let iconName = bundle.object(forInfoDictionaryKey: "CFBundleIconFile") as? String else { return nil }
        let filename = (iconName as NSString).pathExtension.isEmpty ? "\(iconName).icns" : iconName
        let url = resources.appendingPathComponent(filename)
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    private func attach(_ imageURL: URL) throws -> (device: String, mountURL: URL) {
        let data = try run(hdiutilURL, ["attach", imageURL.path, "-plist", "-nobrowse", "-noverify"])
        guard let propertyList = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let entities = propertyList["system-entities"] as? [[String: Any]] else { throw DMGBuilderError.attachmentFailed }
        let device = entities.compactMap { $0["dev-entry"] as? String }.last
        let mount = entities.compactMap { $0["mount-point"] as? String }.last
        guard let device, let mount else { throw DMGBuilderError.attachmentFailed }
        return (device, URL(fileURLWithPath: mount, isDirectory: true))
    }

    private func requireFinderAutomation() throws {
        let script = "tell application \"Finder\" to get name"
        _ = try runFinderAppleScript(["-e", script])
    }

    private func configureFinder(mountURL: URL, manifest: ProjectManifest, backgroundName: String, positions: [(String, Double, Double)]) throws {
        let script = """
        script layoutValues
          property windowWidth : 660
          property windowHeight : 400
          property pixels : 112
          property labelPixels : 12
          property backgroundFile : missing value
          property itemName : ""
          property itemX : 0
          property itemY : 0
        end script

        on run argv
          set volumePath to item 1 of argv
          set windowWidth of layoutValues to (item 2 of argv) as integer
          set windowHeight of layoutValues to (item 3 of argv) as integer
          set pixels of layoutValues to (item 4 of argv) as integer
          set labelPixels of layoutValues to (item 5 of argv) as integer
          set backgroundFile of layoutValues to (POSIX file (volumePath & "/.background/background.png")) as alias
          tell application "Finder"
            set diskFolder to (POSIX file volumePath) as alias
            set diskObject to disk (name of diskFolder)
            open diskObject
            delay 1
            tell container window of diskObject
              set current view to icon view
              set toolbar visible to false
              set statusbar visible to false
              set pathbar visible to false
              set bounds to {100, 100, 100 + (windowWidth of layoutValues), 100 + (windowHeight of layoutValues)}
            end tell
            tell icon view options of container window of diskObject
              set arrangement to not arranged
              set icon size to pixels of layoutValues
              set text size to labelPixels of layoutValues
              set background picture to backgroundFile of layoutValues
            end tell
            -- Reopen so the new icon and label sizes apply before positions are set; positions set
            -- earlier are reinterpreted under the old sizes and drift.
            close container window of diskObject
            open diskObject
            delay 1
          end tell
          set argumentIndex to 6
          repeat while argumentIndex <= (count argv)
            set itemName of layoutValues to item argumentIndex of argv
            set itemX of layoutValues to (item (argumentIndex + 1) of argv) as integer
            set itemY of layoutValues to (item (argumentIndex + 2) of argv) as integer
            tell application "Finder"
              set position of item (itemName of layoutValues) of diskObject to {itemX of layoutValues, itemY of layoutValues}
            end tell
            set argumentIndex to argumentIndex + 3
          end repeat
          tell application "Finder"
            close container window of diskObject
            open diskObject
            update diskObject without registering applications
            delay 1
          end tell
        end run
        """
        // Finder window bounds include the title bar; size the frame so the content area is exactly
        // the designed window.
        var arguments = [
            "-e", script, mountURL.path,
            String(Int(manifest.finder.window.width)),
            String(Int((manifest.finder.window.height + Self.finderTitleBarHeight).rounded())),
            String(Int(manifest.finder.iconSize)),
            String(Int(manifest.finder.textSize ?? 12))
        ]
        for position in positions {
            arguments += [position.0, String(Int(position.1)), String(Int(position.2))]
        }
        _ = try runFinderAppleScript(arguments)
    }

    /// Height of a standard titled window's title bar on this system (Finder windows with the toolbar,
    /// status bar, and path bar hidden).
    static var finderTitleBarHeight: Double {
        let content = NSRect(x: 0, y: 0, width: 100, height: 100)
        let frame = NSWindow.frameRect(forContentRect: content, styleMask: [.titled, .closable, .miniaturizable, .resizable])
        return Double(frame.height - content.height)
    }

    /// Hides Finder support files even when Finder is set to show dot-files.
    private func hideSupportFiles(mountURL: URL) throws {
        for name in [".background", ".VolumeIcon.icns", ".fseventsd"] {
            var url = mountURL.appendingPathComponent(name)
            guard fileManager.fileExists(atPath: url.path) else { continue }
            var values = URLResourceValues()
            values.isHidden = true
            try url.setResourceValues(values)
        }
    }

    private func runFinderAppleScript(_ arguments: [String]) throws -> Data {
        do {
            return try run(osascriptURL, arguments)
        } catch let error as DMGBuilderError {
            if case .toolFailed(let tool, _, let message) = error,
               tool == osascriptURL.lastPathComponent,
               let permissionFailure = DMGBuilderError.finderAutomationFailure(from: message) {
                throw permissionFailure
            }
            throw error
        }
    }

    private func applyVolumeIconIfNeeded(manifest: ProjectManifest, mountURL: URL) throws {
        guard manifest.diskImage.volumeIcon != .system else { return }
        let iconURL = mountURL.appendingPathComponent(".VolumeIcon.icns")
        guard let image = NSImage(contentsOf: iconURL), NSWorkspace.shared.setIcon(image, forFile: mountURL.path, options: []) else {
            throw DMGBuilderError.unsupported("the custom volume icon could not be applied")
        }
    }

    private func run(_ executable: URL, _ arguments: [String]) throws -> Data {
        let process = Process()
        let stdout = Pipe()
        let stderrURL = fileManager.temporaryDirectory.appendingPathComponent("DMGStudioProcess-\(UUID().uuidString).stderr")
        guard fileManager.createFile(atPath: stderrURL.path, contents: nil),
              let stderr = try? FileHandle(forWritingTo: stderrURL) else {
            throw DMGBuilderError.unsupported("a temporary process log could not be created")
        }
        defer {
            try? stderr.close()
            try? fileManager.removeItem(at: stderrURL)
        }
        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = stdout
        process.standardError = stderr
        try process.run()
        let output = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        try stderr.close()
        let errors = (try? Data(contentsOf: stderrURL)) ?? Data()
        guard process.terminationStatus == 0 else {
            let message = String(decoding: errors, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw DMGBuilderError.toolFailed(tool: executable.lastPathComponent, status: process.terminationStatus, message: message)
        }
        return output
    }

    private func safeTopLevelName(_ value: String) -> String {
        let name = URL(fileURLWithPath: value).lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Untitled" : name
    }

    private func solidImage(hex: String, size: NSSize) -> NSImage {
        let image = NSImage(size: size)
        image.lockFocus()
        color(hex: hex).setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()
        image.unlockFocus()
        return image
    }

    /// Draws into a 2× bitmap sized in points, so Finder shows a sharp background at the designed size
    /// regardless of the build machine's display scale.
    private func fittedImage(_ source: NSImage, size: NSSize) -> NSImage {
        let scale = 2
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width) * scale,
            pixelsHigh: Int(size.height) * scale,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return source }
        bitmap.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current?.imageInterpolation = .high
        source.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(bitmap)
        return image
    }

    private func color(hex: String) -> NSColor {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        guard cleaned.count == 6 else { return .windowBackgroundColor }
        return NSColor(
            calibratedRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }
}
