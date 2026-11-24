# DMG Studio

A native macOS visual editor for designing polished drag-to-Applications disk images.

## Prototype features

- Five original starter templates: Blueprint, Glass, Aurora, Editorial, and Minimal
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
- Portable JSON design export
- Build-readiness flow with application signature verification
- Explicit confirmation before attaching unsigned or ad-hoc-signed applications
- Automatic extraction of the selected application's bundled icon
- Per-application icon overrides using SVG, PDF, PNG, TIFF, JPEG, or ICNS artwork
- Retina-aware 660 × 400 point canvas

The current milestone is the visual designer prototype. Rendering Finder metadata and creating the final DMG with `hdiutil` are the next implementation milestone.

## Build and run

```sh
./scripts/package-app.sh
open '.build/DMG Studio.app'
```

The project targets macOS 14 or newer and builds with the Swift toolchain included in Apple Command Line Tools.

## Development

```sh
swift build
```

The repository includes model tests for Xcode environments with XCTest available. This machine currently has Command Line Tools rather than full Xcode, so `swift test` cannot load XCTest locally.
