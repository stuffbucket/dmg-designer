# DMG Studio Project Format

A `.dmgstudio` file is a directory package. It is intentionally provider-neutral and contains no executable scripts.

## Layout

```text
Example.dmgstudio/
  manifest.json
  Assets/
    Background/...
    Content/...
    ItemIcons/...
    VolumeIcon/...
```

`manifest.json` is UTF-8, pretty-printed JSON. `formatVersion` versions the package format independently from `design.schemaVersion`, which preserves the GUI's legacy `DesignConfiguration` schema for lossless migration.

Top-level fields:

- `project`: project display metadata.
- `application`: an external app source rule and optional path. The app bundle is never embedded; `dmgstudio build --app` overrides this path.
- `diskImage`: volume name, output filename, filesystem (`apfs` or `hfsPlus`), image format (`compressedReadOnly`, `readOnly`, or `readWrite`), and optional compression (`zlib`, `lzfse`, or `bzip2`).
- `finder`: window dimensions, background, icon and label sizes, and visible content with coordinates.
- `assets`: declared package-relative assets with roles and original filenames.
- `design`: the complete GUI design model. Other tools may ignore it.

Every package path is relative and must be declared in `assets`. Paths containing `..`, absolute paths, and undeclared references are invalid.

## Source and icon rules

Application items use `source.rule: "application"`; they resolve from `application.path` or a CLI override at build time. `icon.rule: "applicationBundle"` means the icon is derived again from the current app bundle during each build. Rendered application-icon pixels are not saved as that rule.

Custom backgrounds, content, item icon overrides, and volume icons are copied into `Assets`. A custom item icon is preserved but the current builder rejects applying it to an app, because changing the staged app can invalidate its signature. Custom volume icons currently require ICNS.

## Export history

Export history is not part of the project format and never dirties a project. The GUI stores a versioned JSON record under `~/Library/Application Support/DMG Studio/Export History/`, keyed by a SHA-256 identity of the saved project path. It records the successful output path and time plus deterministic SHA-256 identities for the current app-bundle contents and encoded design/build inputs. Unsaved projects keep the same record only in memory until saved.

## Mapping to other builders

The manifest is direct JSON rather than an encoded Swift object graph:

- `diskImage.volumeName`, `filesystem`, `format`, and `compression` map to `hdiutil` create/convert options.
- `finder.window`, `background`, `iconSize`, `textSize`, and item `x`/`y` map to Finder window and icon-view settings. Their numeric dimensions use logical pixels (`px`); Retina background assets may contain 2× backing pixels. `finder.window` is the content area (the builder adds the title bar), and item `x`/`y` are Finder icon centers. DMG Studio's editor positions the icon-and-label stack, so it shifts each item up by half the label block when it writes the manifest.
- The application source and Applications link map to electron-builder `contents` entries.

Adapters should validate unsupported values rather than ignore them. DMG Studio's bundled builder creates unsigned, unnotarized images only; signing and notarization are outside this format and tool.
