# DMG Studio

A native macOS visual editor for designing polished drag-to-Applications disk images.

## Prototype features

- Seven starter templates: Paper, Glass, Aurora, Editorial, Desk and Light Trails (photo backgrounds; see [Photo credits](#photo-credits)), and Minimal
- Finder-style live preview
- Draggable, independently resizable installer and artwork items
- Unified Contents list with native multi-selection
- Alignment, distribution, positioning, and dimension controls
- Undo/redo for slider adjustments, movement, alignment, add, duplicate, and delete operations
- Editable volume name, background artwork, accent, documented grain effect, and instruction treatment
- Selectable install arrow with multiple styles, stroke, color, position, and dimensions
- Label text, color, optional backdrop, and backdrop color controls
- Text, SVG/image, SF Symbol, shape, file, folder, and symbolic-link layers
- Floating object toolbar plus edge and corner resize handles
- Direct numeric X/Y/W/H, rotation, opacity, and corner-radius entry
- Contents, Finder, and Disk Image sidebar panels
- Inline Finder volume-name editing with automatic application-name pickup
- Template, flat-color, SVG/image, desktop-image, and web URL artboards
- Light, dark, and system appearance previews with macOS 15/18/26/27 window chrome presets
- Studio color picker with saturation/value, hue, opacity, hex, and swatches
- Searchable, categorized SF Symbols picker
- Typography controls for family, weight, size, line spacing, tracking, alignment, and fill
- Template switching that preserves the volume name, application source, icon override, and added contents
- Self-contained `.dmgstudio` project packages with embedded design-owned assets
- Independent native project Save/Save As and direct unsigned DMG export commands
- Standard close/quit save handling with an optional stale-export reminder
- Direct APFS or HFS+ DMG creation with `hdiutil` and Finder layout metadata
- Build-readiness flow with application signature verification
- Explicit confirmation before attaching unsigned or ad-hoc-signed applications
- Automatic extraction of the selected application's bundled icon
- Per-application icon overrides using SVG, PDF, PNG, TIFF, JPEG, or ICNS artwork
- Retina-aware 660 × 400 px canvas

Projects save as versioned `.dmgstudio` directory packages. The package format and mappings for other DMG providers are documented in [Documentation/ProjectFormat.md](Documentation/ProjectFormat.md).

DMG export is deliberately unsigned and unnotarized. DMG Studio does not expose signing or notarization as supported build options. Export uses the current in-memory design through temporary staging, so it never implicitly saves, renames, or clears the edited state of a project. Successful-export fingerprints are kept outside project packages in `~/Library/Application Support/DMG Studio/Export History/`.

## Build and run

```sh
./scripts/package-app.sh
open '.build/DMG Studio.app'
```

The packaging script produces `.build/DMG Studio.app` and the separate `.build/artifacts/dmgstudio` CLI executable. Development packaging uses ad-hoc signing by default. A distributable release requires a stable Apple signing identity:

```sh
CONFIGURATION=release \
SIGNING_IDENTITY='Developer ID Application: Example Company (TEAMID)' \
./scripts/package-app.sh
```

Set `CLI_OUTPUT=/path/to/dmgstudio` to choose the CLI destination. Stable signing matters because macOS associates Finder Automation consent with the app’s bundle identifier, Team ID, and code requirement; ad-hoc development builds may need to request consent again after rebuilding.

DMG Studio uses Finder Automation to apply the exported disk image’s background, window settings, and item positions. If a development build has a stale denial, reset only its Apple Events consent, relaunch the packaged app, and retry:

```sh
tccutil reset AppleEvents com.stuffbucket.dmg-designer
```

This reset is a development troubleshooting step, not normal end-user setup. The project targets macOS 14 or newer and builds with the Swift toolchain included in Apple Command Line Tools.

## CLI

```sh
dmgstudio validate Example.dmgstudio
dmgstudio inspect Example.dmgstudio
dmgstudio build Example.dmgstudio --output Example.dmg
dmgstudio build Example.dmgstudio --output Example.dmg --app /path/to/Example.app
```

The CLI reads the same manifest and uses the same builder as the GUI. Errors return a nonzero exit status and progress is written to standard error.

## Development

```sh
swift build
swift test
```

The model and core tests require XCTest. On Command Line Tools installations where XCTest is unavailable, `swift test` cannot compile the test targets; `swift build` and CLI smoke commands remain available.

## Photo credits

The Desk and Light Trails templates use photos under the [Unsplash License](https://unsplash.com/license):

- Desk: Photo by [Abdul Artega](https://unsplash.com/@abdulartega) on [Unsplash](https://unsplash.com/photos/6_fTMTi0HaQ)
- Light Trails: Photo by [Logan Voss](https://unsplash.com/@loganvoss) on [Unsplash](https://unsplash.com/photos/iPK7vPKkepQ)

The template gallery shows the same credits, and `Resources/TemplateBackgrounds/CREDITS.md` lists them next to the files.
