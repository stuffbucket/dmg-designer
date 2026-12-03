---
name: dmgstudio-cli
description: Build and run the `dmgstudio` command-line tool to validate or inspect `.dmgstudio` project packages, or build a DMG from one headlessly. Includes a script that writes a minimal sample project. Use when you change DMGStudioCore (manifest, archive, DMGBuilder, CLI parsing), when asked to build a DMG without the GUI, or when you need a project package to test with.
---

# dmgstudio CLI

`dmgstudio` (in `Sources/dmgstudio/main.swift`) is a thin wrapper over `DMGStudioCore`. It uses the same manifest loader and `DMGBuilder` as the GUI.

## Build the tool

```sh
./scripts/package-app.sh          # writes .build/artifacts/dmgstudio (ad-hoc signed) along with the .app
# or, for the CLI alone:
swift build --product dmgstudio   # writes .build/debug/dmgstudio
```

If the build fails because of code you are not working on (another session may be editing `Sources/` at the same time), wait a minute and retry. Don't fix that code.

## Get a project package

You don't need the GUI for this. `make-sample-project.sh` in this directory writes a minimal valid package: a solid `#2B4C7E` background, an app item at (180,200), an Applications link at (480,200), an APFS image with lzfse compression, no assets, and an empty `design`.

```sh
P=$(.claude/skills/dmgstudio-cli/make-sample-project.sh /tmp/dmgcli "Sample App")   # prints /tmp/dmgcli/Sample.dmgstudio
```

Edit `$P/manifest.json` to cover other cases. The schema is in `Documentation/ProjectFormat.md`, and the Codable types are in `Sources/DMGStudioCore/ProjectManifest.swift`. Every asset must be listed in `assets` and exist inside the package. A project saved from the GUI (Cmd+S) is also a `.dmgstudio` directory, with a full `design` object.

## Commands (all verified end to end)

```sh
CLI=.build/artifacts/dmgstudio
$CLI validate "$P"   # -> "Valid: …/Sample.dmgstudio (format 1)", exit 0
$CLI inspect  "$P"   # project, volume, output, filesystem, format, compression, app, item and asset counts
$CLI build "$P" --output /tmp/dmgcli/Sample.dmg --app "$PWD/.build/DMG Studio.app"   # any .app works; ~20 s
```

Progress lines ("Checking Finder access", "Staging contents", "Creating writable disk image", "Applying Finder layout", "Converting final disk image", "Built …") and errors go to **stderr**. Failures exit with status 1. Unknown commands or options also print the usage text. Expected failures:
- `build` without `--app`, when `application.path` is null: `No application source is available. Attach an app in the project or pass --app <path>.`
- `build` when `--output` already exists: `The output already exists: …`. Delete the file first (`rm -f`).

Check the result:

```sh
hdiutil imageinfo /tmp/dmgcli/Sample.dmg | grep '^Format:'          # ULFO for lzfse, UDZO zlib, UDBZ bzip2, UDRO, UDRW
M=$(mktemp -d) && hdiutil attach -nobrowse -readonly -mountpoint "$M" /tmp/dmgcli/Sample.dmg >/dev/null
ls -la "$M"        # .background/background.png, .DS_Store (Finder layout), Sample.app, Applications -> /Applications
hdiutil detach "$M" -quiet
```

## Side effects of `build`

`DMGBuilder.build` runs these steps in order:

1. Validate the project.
2. Stage the items in `$TMPDIR/DMGStudioBuild-*`.
3. Create a writable image with `hdiutil create` (UDRW).
4. Attach it and **use `osascript` to make Finder set the background, the window size and the icon positions**.
5. Detach it.
6. Run `hdiutil convert` to produce the final format.

- The Finder step needs Automation consent for the process that runs `osascript`, which is your terminal when you use the CLI. On first use macOS shows a consent prompt. Error -1743 means consent was denied and -1744 means it is still needed. Fix it in System Settings → Privacy & Security → Automation. For the GUI app, `tccutil reset AppleEvents com.stuffbucket.dmg-designer` clears a stale denial.
- While the layout is applied, Finder briefly opens a window for the mounted volume and may take focus. Don't run a build while you or another session is driving the GUI with real input (see `drive-dmg-studio`).
- Exports are unsigned and unnotarized by design. Custom per-item icons are rejected. Volume icons must be ICNS.
