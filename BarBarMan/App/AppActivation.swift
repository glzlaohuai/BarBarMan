//
//  AppActivation.swift
//  BarBarMan
//

import AppKit

/// Shows BarBarMan in the Dock and the app switcher only while one of its windows is open.
///
/// The Dock icon follows the windows that are actually open rather than a show/close counter, so
/// showing a window that is already open (⌘, in Settings, clicking the Dock icon, launching the
/// app again…) can never leave the icon behind once everything is closed.
@MainActor
final class AppActivation {
    static let shared = AppActivation()

    /// The app the user was in before switching to BarBarMan; it gets focus back afterwards.
    private var previousApp: NSRunningApplication?
    private var observers: [NSObjectProtocol] = []
    private var isUpdateScheduled = false

    private init() {}

    /// Starts following window closes and app switches. Call once at launch.
    func start() {
        guard observers.isEmpty else { return }
        observers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { AppActivation.shared.scheduleUpdate() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let pid = app?.processIdentifier
            MainActor.assumeIsolated { AppActivation.shared.applicationDidActivate(pid: pid) }
        })
    }

    /// Call right before showing a window: BarBarMan joins the Dock and the app switcher.
    func windowWillShow() {
        if let front = NSWorkspace.shared.frontmostApplication, front != .current {
            previousApp = front
        }
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
    }

    private func applicationDidActivate(pid: pid_t?) {
        guard let pid, pid != getpid(), let app = NSRunningApplication(processIdentifier: pid) else { return }
        previousApp = app
    }

    /// The window is still on screen while `willClose` is posted, so check once it's gone.
    private func scheduleUpdate() {
        guard !isUpdateScheduled else { return }
        isUpdateScheduled = true
        DispatchQueue.main.async {
            AppActivation.shared.isUpdateScheduled = false
            AppActivation.shared.leaveDockIfNoWindowsAreOpen()
        }
    }

    private func leaveDockIfNoWindowsAreOpen() {
        guard NSApp.activationPolicy() == .regular, !hasOpenWindows else { return }
        let wasActive = NSApp.isActive
        NSApp.setActivationPolicy(.accessory)
        // Hand focus back to where the user came from rather than leaving an invisible app active.
        if wasActive, let previousApp, !previousApp.isTerminated {
            _ = previousApp.activate(from: .current)
        }
    }

    /// Titled windows (Settings, the welcome guide, the About panel…) that are open or minimized.
    /// The panel is borderless and doesn't count.
    private var hasOpenWindows: Bool {
        NSApp.windows.contains { window in
            window.styleMask.contains(.titled) && (window.isVisible || window.isMiniaturized)
        }
    }
}
