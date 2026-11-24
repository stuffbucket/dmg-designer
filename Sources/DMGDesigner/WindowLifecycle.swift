import AppKit
import SwiftUI

@MainActor
final class AppLifecycleRegistry {
    static let shared = AppLifecycleRegistry()

    weak var activeSession: ProjectSession?
    private(set) var terminationApproved = false
    private var terminationPending = false

    func register(_ session: ProjectSession) {
        activeSession = session
    }

    func applicationShouldTerminate(_ application: NSApplication) -> NSApplication.TerminateReply {
        if terminationApproved { return .terminateNow }
        guard !terminationPending else { return .terminateLater }
        guard let activeSession else { return .terminateNow }

        terminationPending = true
        activeSession.requestFinalization { [weak self] approved in
            guard let self else {
                application.reply(toApplicationShouldTerminate: false)
                return
            }
            self.terminationPending = false
            self.terminationApproved = approved
            application.reply(toApplicationShouldTerminate: approved)
        }
        return .terminateLater
    }
}

@MainActor
final class DMGStudioApplicationDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        AppLifecycleRegistry.shared.applicationShouldTerminate(sender)
    }
}

@MainActor
final class WindowLifecycleCoordinator {
    static let shared = WindowLifecycleCoordinator()

    private var proxies: [ObjectIdentifier: WindowDelegateProxy] = [:]

    func install(on window: NSWindow, session: ProjectSession) {
        let identifier = ObjectIdentifier(window)
        if let proxy = proxies[identifier] {
            proxy.session = session
            return
        }
        let proxy = WindowDelegateProxy(window: window, session: session, previousDelegate: window.delegate)
        proxies[identifier] = proxy
        window.delegate = proxy
    }

    func closeApprovedWindow() {
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow else { return }
        if let proxy = proxies[ObjectIdentifier(window)] {
            proxy.closeWithoutAnotherPrompt()
        } else {
            window.performClose(nil)
        }
    }

    private final class WindowDelegateProxy: NSObject, NSWindowDelegate {
        weak var window: NSWindow?
        weak var session: ProjectSession?
        weak var previousDelegate: NSWindowDelegate?
        private var closeApproved = false

        init(window: NSWindow, session: ProjectSession, previousDelegate: NSWindowDelegate?) {
            self.window = window
            self.session = session
            self.previousDelegate = previousDelegate
        }

        func windowShouldClose(_ sender: NSWindow) -> Bool {
            if closeApproved || AppLifecycleRegistry.shared.terminationApproved {
                return previousDelegate?.windowShouldClose?(sender) ?? true
            }
            guard let session else { return previousDelegate?.windowShouldClose?(sender) ?? true }
            session.requestFinalization { [weak self, weak sender] approved in
                guard approved, let self, let sender else { return }
                self.closeApproved = true
                sender.performClose(nil)
            }
            return false
        }

        @MainActor
        func closeWithoutAnotherPrompt() {
            closeApproved = true
            window?.performClose(nil)
        }

        override func responds(to selector: Selector!) -> Bool {
            if selector == #selector(NSWindowDelegate.windowShouldClose(_:)) { return true }
            return super.responds(to: selector) || previousDelegate?.responds(to: selector) == true
        }

        override func forwardingTarget(for selector: Selector!) -> Any? {
            if previousDelegate?.responds(to: selector) == true { return previousDelegate }
            return super.forwardingTarget(for: selector)
        }
    }
}

struct WindowLifecycleInstaller: NSViewRepresentable {
    let session: ProjectSession

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        install(for: view)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        install(for: view)
    }

    private func install(for view: NSView) {
        DispatchQueue.main.async { [weak view, session] in
            guard let window = view?.window else { return }
            AppLifecycleRegistry.shared.register(session)
            WindowLifecycleCoordinator.shared.install(on: window, session: session)
        }
    }
}
