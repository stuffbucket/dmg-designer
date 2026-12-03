// Real-input driver for the DMG Studio GUI (process name "DMGDesigner").
//
// Coordinates are WINDOW-RELATIVE POINTS of the app's main window unless --global is given.
// `ui shot` writes a 1x PNG by default, so a pixel in the screenshot is directly a click point.
// With --retina the PNG is 2x and window point = pixel / 2.
//
// Events are real CGEvents posted to the HID tap (not System Events AX actions), so SwiftUI
// hit testing, hover, drag gestures and focus all behave as with a physical mouse/keyboard.
// The calling terminal needs Accessibility (to post events) and Screen Recording (to capture).

import AppKit
import CoreGraphics
import Foundation

let processName = "DMGDesigner"                       // executable name (pgrep/pkill -x)
let bundleID = "com.stuffbucket.dmg-designer"         // CGWindowList owner name is "DMG Studio", so match by PID

func appPIDs() -> Set<pid_t> {
    Set(NSWorkspace.shared.runningApplications
        .filter { $0.bundleIdentifier == bundleID || $0.executableURL?.lastPathComponent == processName }
        .map(\.processIdentifier))
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data(("ui: " + message + "\n").utf8))
    exit(1)
}

struct Window { let id: CGWindowID; let frame: CGRect }

/// Largest normal-layer on-screen window owned by the app.
func mainWindow() -> Window? {
    let pids = appPIDs()
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        as? [[String: Any]] else { return nil }
    var best: Window?
    for info in list {
        guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
              (info[kCGWindowLayer as String] as? Int) == 0,
              let id = info[kCGWindowNumber as String] as? CGWindowID,
              let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: boundsDict),
              frame.height > 100 else { continue }   // skip menu-bar strips the app also owns
        if frame.width * frame.height > (best.map { $0.frame.width * $0.frame.height } ?? 0) {
            best = Window(id: id, frame: frame)
        }
    }
    return best
}

func requireWindow() -> Window {
    guard let window = mainWindow() else { fail("no on-screen window for process \(processName); is the app running?") }
    return window
}

func activate() {
    guard let app = NSWorkspace.shared.runningApplications.first(where: { appPIDs().contains($0.processIdentifier) })
    else { return }
    if !app.isActive {
        app.activate()
        usleep(250_000)
    }
}

var args = Array(CommandLine.arguments.dropFirst())
let global = args.contains("--global")
args.removeAll { $0 == "--global" }
guard let command = args.first else {
    fail("usage: ui wait [secs] | window | shot <out.png> [--retina] [--window-only] | click|dclick|rclick|move <x> <y> | drag <x1> <y1> <x2> <y2> | key <combo> | type <text>  [--global]")
}
let rest = Array(args.dropFirst())

func number(_ index: Int) -> Double {
    guard index < rest.count, let value = Double(rest[index]) else { fail("\(command): expected number at argument \(index + 1)") }
    return value
}

func point(_ x: Double, _ y: Double) -> CGPoint {
    if global { return CGPoint(x: x, y: y) }
    let frame = requireWindow().frame
    // A point outside the window would land in whatever app is behind it. Refuse instead.
    guard x >= 0, y >= 0, x < frame.width, y < frame.height else {
        fail("(\(x), \(y)) is outside the \(Int(frame.width))x\(Int(frame.height)) window; refusing (use --global to override)")
    }
    return CGPoint(x: frame.minX + x, y: frame.minY + y)
}

func post(_ type: CGEventType, _ p: CGPoint, button: CGMouseButton = .left, clicks: Int64 = 1) {
    let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: button)
    event?.setIntegerValueField(.mouseEventClickState, value: clicks)
    event?.post(tap: .cghidEventTap)
}

func click(_ p: CGPoint, count: Int = 1, right: Bool = false) {
    post(.mouseMoved, p)
    usleep(120_000)
    for n in 1...count {
        post(right ? .rightMouseDown : .leftMouseDown, p, button: right ? .right : .left, clicks: Int64(n))
        usleep(50_000)
        post(right ? .rightMouseUp : .leftMouseUp, p, button: right ? .right : .left, clicks: Int64(n))
        usleep(80_000)
    }
}

let keyCodes: [String: CGKeyCode] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12,
    "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23,
    "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34,
    "p": 35, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46,
    ".": 47, "`": 50,
    "return": 36, "enter": 36, "tab": 48, "space": 49, "delete": 51, "backspace": 51, "escape": 53, "esc": 53,
    "forwarddelete": 117, "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
    "left": 123, "right": 124, "down": 125, "up": 126,
]

func pressKey(_ combo: String) {
    var flags: CGEventFlags = []
    var keyName: String?
    for part in combo.lowercased().split(separator: "+").map(String.init) {
        switch part {
        case "cmd", "command": flags.insert(.maskCommand)
        case "shift": flags.insert(.maskShift)
        case "opt", "option", "alt": flags.insert(.maskAlternate)
        case "ctrl", "control": flags.insert(.maskControl)
        default: keyName = part
        }
    }
    guard let name = keyName, let code = keyCodes[name] else { fail("unknown key in \"\(combo)\"") }
    activate()
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
        usleep(40_000)
    }
}

func typeText(_ text: String) {
    for scalar in text.utf16 {
        var unit = scalar
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
            event?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &unit)
            event?.flags = []   // never inherit a modifier left over from a preceding `key cmd+...`
            event?.post(tap: .cghidEventTap)
            usleep(10_000)
        }
        usleep(25_000)
    }
}

switch command {
case "wait":
    // Poll until the main window is on screen (default 15 s), then print its geometry.
    let deadline = Date().addingTimeInterval(rest.first.flatMap(Double.init) ?? 15)
    while mainWindow() == nil {
        if Date() > deadline { fail("timed out waiting for a \(processName) window") }
        usleep(200_000)
    }
    usleep(500_000)   // let SwiftUI finish its first layout pass
    let w = requireWindow()
    print("id=\(w.id) x=\(Int(w.frame.minX)) y=\(Int(w.frame.minY)) w=\(Int(w.frame.width)) h=\(Int(w.frame.height))")
case "window":
    let w = requireWindow()
    print("id=\(w.id) x=\(Int(w.frame.minX)) y=\(Int(w.frame.minY)) w=\(Int(w.frame.width)) h=\(Int(w.frame.height))")
case "shot":
    // Default: downscaled to 1x so screenshot pixels == window points (feed straight to click/drag).
    // --retina keeps the native 2x capture for inspecting fine detail (then point = pixel / 2).
    guard let out = rest.first(where: { !$0.hasPrefix("--") }) else { fail("shot: output path required") }
    let w = requireWindow()
    func run(_ tool: String, _ arguments: [String]) -> Bool {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: tool)
        task.arguments = arguments
        task.standardOutput = FileHandle.nullDevice
        guard (try? task.run()) != nil else { return false }
        task.waitUntilExit()
        return task.terminationStatus == 0
    }
    // Default: capture the window's screen rect (-R) with the app frontmost, so context menus,
    // popovers and panels drawn over the window are included. --window-only captures just the
    // window's own backing store (-l, -o = no shadow): immune to overlapping windows, but misses menus.
    let f = w.frame
    let captureArgs = rest.contains("--window-only")
        ? ["-x", "-o", "-l", String(w.id), out]
        : ["-x", "-R\(Int(f.minX)),\(Int(f.minY)),\(Int(f.width)),\(Int(f.height))", out]
    if !rest.contains("--window-only") { activate() }
    guard run("/usr/sbin/screencapture", captureArgs),
          FileManager.default.fileExists(atPath: out) else {
        fail("screencapture failed (missing output directory, or no Screen Recording permission?)")
    }
    if !rest.contains("--retina") {
        _ = run("/usr/bin/sips", ["-z", String(Int(w.frame.height)), String(Int(w.frame.width)), out])
    }
    print(out)
case "move":
    let p = point(number(0), number(1)); activate(); post(.mouseMoved, p)
case "click":
    let p = point(number(0), number(1)); activate(); click(p)
case "dclick":
    let p = point(number(0), number(1)); activate(); click(p, count: 2)
case "rclick":
    let p = point(number(0), number(1)); activate(); click(p, right: true)
case "drag":
    let from = point(number(0), number(1)), to = point(number(2), number(3))
    activate()
    post(.mouseMoved, from); usleep(120_000)
    post(.leftMouseDown, from); usleep(120_000)
    let steps = 20
    for i in 1...steps {
        let t = Double(i) / Double(steps)
        post(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
        usleep(16_000)
    }
    usleep(100_000)
    post(.leftMouseUp, to)
case "key":
    guard let combo = rest.first else { fail("key: combo required, e.g. cmd+z, delete, escape") }
    pressKey(combo)
case "type":
    activate(); typeText(rest.joined(separator: " "))
default:
    fail("unknown command \(command)")
}
