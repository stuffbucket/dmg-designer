import DMGStudioCore
import Foundation

@main
struct DMGStudioCLI {
    static func main() {
        do {
            let invocation = try CLIInvocation.parse(Array(CommandLine.arguments.dropFirst()))
            switch invocation {
            case .validate(let project):
                let url = URL(fileURLWithPath: project)
                let manifest = try ProjectArchive.load(from: url)
                _ = try DMGBuildPlan(manifest: manifest)
                writeError("Valid: \(url.path) (format \(manifest.formatVersion))")
            case .inspect(let project):
                let url = URL(fileURLWithPath: project)
                let manifest = try ProjectArchive.load(from: url)
                print("Project: \(manifest.project.name)")
                print("Format version: \(manifest.formatVersion)")
                print("Volume: \(manifest.diskImage.volumeName)")
                print("Output: \(manifest.diskImage.outputFilename)")
                print("Filesystem: \(manifest.diskImage.filesystem.rawValue)")
                print("Image format: \(manifest.diskImage.format.rawValue)")
                print("Compression: \(manifest.diskImage.compression?.rawValue ?? "none")")
                print("Application: \(manifest.application.path ?? "CLI override required")")
                print("Finder items: \(manifest.finder.items.count)")
                print("Embedded assets: \(manifest.assets.count)")
            case .build(let project, let output, let app):
                let projectURL = URL(fileURLWithPath: project)
                let outputURL = URL(fileURLWithPath: output)
                let appURL = app.map { URL(fileURLWithPath: $0) }
                try DMGBuilder().build(projectURL: projectURL, outputURL: outputURL, appOverrideURL: appURL) {
                    writeError($0)
                }
            }
        } catch {
            writeError("dmgstudio: \(error.localizedDescription)")
            if error is CLIParseError { writeError(CLIInvocation.usage) }
            Foundation.exit(1)
        }
    }

    private static func writeError(_ value: String) {
        FileHandle.standardError.write(Data((value + "\n").utf8))
    }
}
