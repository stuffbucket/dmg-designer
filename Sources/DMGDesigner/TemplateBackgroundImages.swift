import Foundation

/// Credit for a photograph used under the Unsplash License. The license doesn't require attribution,
/// but Unsplash asks for it: "Photo by <photographer> on Unsplash", linking the photographer's
/// profile and the photo's page.
struct PhotoCredit: Hashable, Sendable {
    let photographer: String
    let profileURL: URL
    let photoURL: URL

    var text: String { "Photo by \(photographer) on Unsplash" }

    /// `text` with the photographer linked to their profile and "Unsplash" to the photo's page.
    var attributedText: AttributedString {
        var credit = AttributedString("Photo by ")
        var name = AttributedString(photographer)
        name.link = profileURL
        var unsplash = AttributedString("Unsplash")
        unsplash.link = photoURL
        credit += name
        credit += AttributedString(" on ")
        credit += unsplash
        return credit
    }
}

/// Photographs that templates use as their Finder background. Credits are also listed in
/// `Resources/TemplateBackgrounds/CREDITS.md`.
///
/// The packaged app carries them in `Contents/Resources/TemplateBackgrounds` (copied by
/// `scripts/package-app.sh`). Unbundled builds (`swift run`, tests) read them from the repository's
/// `Resources/TemplateBackgrounds`. Saving a project copies the image into the project package, so a
/// saved design never depends on either location.
enum TemplateBackgroundImages {
    struct Photo: Sendable {
        let filename: String
        let credit: PhotoCredit
    }

    static let directoryName = "TemplateBackgrounds"

    /// A white desk with a laptop, glasses, and a notebook at the right.
    static let desk = Photo(
        filename: "abdul-artega-6_fTMTi0HaQ-unsplash.jpg",
        credit: PhotoCredit(
            photographer: "Abdul Artega",
            profileURL: URL(string: "https://unsplash.com/@abdulartega")!,
            photoURL: URL(string: "https://unsplash.com/photos/6_fTMTi0HaQ")!
        )
    )

    /// Red-to-violet streaks of light.
    static let lightStreaks = Photo(
        filename: "logan-voss-iPK7vPKkepQ-unsplash.png",
        credit: PhotoCredit(
            photographer: "Logan Voss",
            profileURL: URL(string: "https://unsplash.com/@loganvoss")!,
            photoURL: URL(string: "https://unsplash.com/photos/iPK7vPKkepQ")!
        )
    )

    static func url(for filename: String) -> URL {
        if let resources = Bundle.main.resourceURL {
            let bundled = resources.appending(path: directoryName).appending(path: filename)
            if FileManager.default.fileExists(atPath: bundled.path) { return bundled }
        }
        return repositoryResources.appending(path: directoryName).appending(path: filename)
    }

    /// `<repo>/Resources`, located from this source file (`<repo>/Sources/DMGDesigner/…`).
    private static var repositoryResources: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Resources")
    }
}
