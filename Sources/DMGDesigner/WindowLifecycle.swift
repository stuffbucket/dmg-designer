import AppKit
import SwiftUI

@MainActor
final class AppLifecycleRegistry {
    static let shared = AppLifecycleRegistry()

    private(set) var terminationApproved = false
    private var terminationPending = false
    private var sessions: [WeakProjectSession] = []

    func register(_ session: ProjectSession) {
        sessions.removeAll { $0.value == nil }
        guard !sessions.contains(where: { $0.value === session }) else { return }
        sessions.append(WeakProjectSession(session))
    }

    func unregister(_ session: ProjectSession?) {
        sessions.removeAll { $0.value == nil || $0.value === session }
    }

    func applicationShouldTerminate(_ application: NSApplication) -> NSApplication.TerminateReply {
        if terminationApproved { return .terminateNow }
        guard !terminationPending else { return .terminateLater }

        let liveSessions = sessions.compactMap(\.value)
        guard !liveSessions.isEmpty else { return .terminateNow }
        terminationPending = true
        finalize(liveSessions, at: 0, application: application)
        return .terminateLater
    }

    private func finalize(_ liveSessions: [ProjectSession], at index: Int, application: NSApplication) {
        guard index < liveSessions.count else {
            terminationPending = false
            terminationApproved = true
            application.reply(toApplicationShouldTerminate: true)
            return
        }
        liveSessions[index].requestFinalization { [weak self] approved in
            guard let self else {
                application.reply(toApplicationShouldTerminate: false)
                return
            }
            guard approved else {
                self.terminationPending = false
                application.reply(toApplicationShouldTerminate: false)
                return
            }
            self.finalize(liveSessions, at: index + 1, application: application)
        }
    }

    private final class WeakProjectSession {
        weak var value: ProjectSession?
        init(_ value: ProjectSession) { self.value = value }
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
        session.window = window
        let identifier = ObjectIdentifier(window)
        if let proxy = proxies[identifier] {
            proxy.session = session
            return
        }
        let proxy = WindowDelegateProxy(window: window, session: session, previousDelegate: window.delegate)
        proxies[identifier] = proxy
        window.delegate = proxy
    }

    func closeApprovedWindow(for session: ProjectSession) {
        guard let window = session.window else { return }
        if let proxy = proxies[ObjectIdentifier(window)] {
            proxy.closeWithoutAnotherPrompt()
        } else {
            window.performClose(nil)
        }
    }

    private func removeProxy(for window: NSWindow) {
        proxies[ObjectIdentifier(window)] = nil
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

        func windowWillClose(_ notification: Notification) {
            previousDelegate?.windowWillClose?(notification)
            AppLifecycleRegistry.shared.unregister(session)
            if let window {
                WindowLifecycleCoordinator.shared.removeProxy(for: window)
            }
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
