---
name: drive-dmg-studio
description: Build, launch, click through, type into, and screenshot the DMG Studio macOS GUI (SwiftUI executable `DMGDesigner`) to see a change working in the real app. Use when asked to run, open, demo, or screenshot the app, or to visually verify a canvas, inspector, sidebar, template, or gallery change beyond unit tests.
---

# Drive the DMG Studio GUI

Two scripts live in this directory. Call them by path from the repo root:

- `launch [--build]` quits any running instance, waits for the old process to exit, opens `.build/DMG Studio.app` and waits until its window is on screen. With `--build`, or when the bundle is missing, it runs `scripts/package-app.sh` first. It prints the window geometry.
- `ui <command>` sends real input and takes screenshots. The first call compiles `ui.swift` into `$TMPDIR/dmg-studio-ui/` (about 1 s). Later calls start instantly, and the binary rebuilds whenever `ui.swift` is newer.

```sh
S=.claude/skills/drive-dmg-studio
$S/launch --build              # package-app.sh (incremental, ~2 s when nothing changed) + relaunch
mkdir -p /tmp/dmg && $S/ui shot /tmp/dmg/01.png   # then Read the PNG to look at it
$S/ui click 617 300            # Glass template card -> designer opens
$S/ui shot /tmp/dmg/02.png
```

Rebuild with `--build` after you change any source, or you will be looking at the old binary. If the build fails because of code you are not working on (another session may be editing `Sources/` at the same time), wait a minute and retry. Don't fix that code.

## Coordinates

All coordinates are **window-relative points**. By default `ui shot` writes a **1x** PNG (1280x820 for the default window), so **a pixel position read off the screenshot can be passed straight to `click`**. Use `--retina` only when you need fine detail; that image is 2x, so divide its pixels by 2 to get points. Points outside the window are **refused**, with exit status 1, because a click just past the edge would land in whatever app is behind the window. Add `--global` to any input command to use screen coordinates and skip that check.

## Commands

| Command | Effect |
|---|---|
| `ui wait [secs]` | Polls until the main window is on screen, then prints `id= x= y= w= h=` |
| `ui window` | Prints the window id and frame in global points |
| `ui shot <png> [--retina] [--window-only]` | Brings the app to the front and captures the window's screen rect. Menus and popovers drawn over the window are included. `--window-only` captures with `screencapture -l` instead: overlapping windows don't matter, but menus and popovers are left out |
| `ui click / dclick / rclick / move <x> <y>` | Left click, double click, right click, or hover |
| `ui drag <x1> <y1> <x2> <y2>` | Press, then 20 interpolated `leftMouseDragged` steps, then release. Canvas moves and resize handles respond to it |
| `ui key <combo>` | e.g. `cmd+z`, `cmd+shift+z`, `cmd+a`, `return`, `escape`, `delete`, `tab`, `left`, `up` |
| `ui type <text>` | Types Unicode text into the focused field |

Before every input, the app is brought to the front. Wait about 0.3 to 0.8 s before a `shot` so SwiftUI animations can finish. Foreground `sleep` may be blocked in this environment, so use `perl -e 'select(undef,undef,undef,0.6)'`.

## Landmarks in the default 1280x820 window

Coordinates are in window points. Confirm them on a fresh screenshot, because the layout changes as the code evolves.

- **Template gallery** (the start screen): Paper (235,300), Glass (617,300), Aurora (1000,300), Editorial (235,620), Desk (617,620), Light Trails (1000,620), "+ Blank Design" (1143,76). Minimal is on a third row, below the fold. A single click on a card opens the designer. Click a card's title or summary (for example Light Trails at (900,745)), not the photo credit under a photo card's preview, which is a link. The gallery's scroll position can change between a screenshot and the next click, and a click near the bottom edge may scroll instead of open, so screenshot right before you click.
- **Designer toolbar** (top right): template gallery `square.grid.2x2` (1072,26), Finder-window screenshot (1112,26), scene screenshot (1152,26), Save (1211,26), Build DMG (1248,26). Screenshot, Save and Build open modal panels or sheets, so expect one.
- **Left sidebar tabs** at y≈76: Layers (69), Finder (96), Application (124), Disk Image (151). Layer rows start at y≈125 and are 28 pt apart. According to the code, right-clicking a layer row opens its context menu (`LayerOutlineView`); this hasn't been tried with `ui rclick` yet. Canvas items have no context menu, and right-clicking one only changes the selection.
- **Canvas tool palette** at y≈86: Select (436), Content (475), Text (531), Shape (587), Path/Arrow (643), Artboard (704), Delete (743). The chevrons just to the right of the tools open their option menus.
- **Finder window preview**: the title bar is at y≈237, and the 660x400 px content starts at about (262,253). Clicking an item selects it, dragging moves it, and `escape` deselects.
- **Inspector** (x 972 to 1268, shown only when something is selected): Position X field (1030,153), Y field (1128,153), W (1030,302), H (1128,302).

Verified recipe for editing a numeric field: `ui dclick 1030 153 && ui key cmd+a && ui type 300 && ui key return`.

## Pitfalls

- **Don't use System Events `click at {x,y}`.** It runs an accessibility action on whatever element it hit-tests, not a real click. It has opened the wrong template and triggered navigation nobody asked for. Use `ui click`, which posts CGEvents to the HID event tap.
- In CGWindowList, the window owner is named **"DMG Studio"**, not `DMGDesigner`. `ui` matches windows by PID, using bundle id `com.stuffbucket.dmg-designer` or the executable name. Use `pgrep`/`pkill -x DMGDesigner` for the process.
- Running `open` while the previous instance is still exiting can leave a windowless or duplicate process. `launch` waits for the old one to exit. If `pgrep -lx DMGDesigner` lists two PIDs, run `pkill -x DMGDesigner` and launch again.
- The app does not restore state: every launch starts on the template gallery with an "Untitled" document. If a launch opens straight into the designer, or the selection or document changes without you doing anything, **another agent or session is probably driving the same app**. Coordinate with it before you click.
- Real events move the user's actual cursor and take focus. With `--global`, a stray coordinate clicks into other apps (this has happened with Figma behind the window), so prefer window-relative points. Don't drive the app while someone else is using the machine or the app.
- `ui` needs the terminal to have the **Accessibility** permission to post events and **Screen Recording** to capture. If clicks do nothing, check Accessibility. If `shot` fails or the image is blank or wallpaper, check Screen Recording.
- Text typed with `ui type` always has its modifier flags cleared, because a `cmd` left over from `key cmd+a` would otherwise turn "300" into cmd-3 cmd-0 cmd-0.
- Building a DMG from the GUI drives Finder via Apple Events (first use triggers a consent prompt). For headless builds, see the `dmgstudio-cli` skill.

## Related

- Unit tests: `swift test`. This needs XCTest. On a Command Line Tools-only toolchain (`xcode-select -p` prints `/Library/Developer/CommandLineTools`) the test targets may fail to compile; `swift build` still works. Don't run it while another session is running `package-app.sh`, because both contend for the `.build` lock.
- Files: `ui.swift` (the driver source), `ui` (compile-and-run wrapper), `launch`.
