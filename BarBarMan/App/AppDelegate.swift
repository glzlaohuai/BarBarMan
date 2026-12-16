//
//  AppDelegate.swift
//  BarBarMan
//

import AppKit
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var environment: AppEnvironment?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // BarBarMan lives in the menu bar: never let the system reclaim it just because no
        // window is open.
        ProcessInfo.processInfo.disableAutomaticTermination("BarBarMan manages the menu bar")
        ProcessInfo.processInfo.disableSuddenTermination()

        MainMenuBuilder.install(target: self)
        AppActivation.shared.start()
        Task {
            // Two copies managing the same menu bar would fight over it: the newest one wins.
            await Self.terminateOtherInstances()
            let environment = AppEnvironment()
            self.environment = environment
            environment.start()
        }
    }

    private static func terminateOtherInstances() async {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0 != NSRunningApplication.current }
        guard !others.isEmpty else { return }
        Log.app.notice("Terminating \(others.count) other BarBarMan instance(s)")
        others.forEach { $0.terminate() }
        for _ in 0 ..< 20 where others.contains(where: { !$0.isTerminated }) {
            try? await Task.sleep(for: .milliseconds(100))
        }
        others.filter { !$0.isTerminated }.forEach { $0.forceTerminate() }
        // Give Control Center a moment to remove the old status items.
        try? await Task.sleep(for: .milliseconds(300))
    }

    // MARK: Staying alive

    /// Closing BarBarMan's windows never quits it — it keeps running in the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// BarBarMan only quits when the user explicitly chooses "Quit BarBarMan" (in Settings or
    /// the menu bar icon's menu). ⌘Q and the Dock's "Quit" just close its windows. Logging out,
    /// restarting, Activity Monitor, scripts and newer copies of BarBarMan can still quit it.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if AppTermination.isExplicitQuitRequested { return .terminateNow }

        if let event = NSAppleEventManager.shared().currentAppleEvent,
           event.eventClass == AppTermination.fourCharCode("aevt"),
           event.eventID == AppTermination.fourCharCode("quit") {
            // Log out / restart / shut down carry a reason and must never be blocked.
            if event.attributeDescriptor(forKeyword: AppTermination.fourCharCode("why?")) != nil {
                return .terminateNow
            }
            // "Quit" from the Dock icon (only shown while a window is open) closes the windows.
            if let pid = event.attributeDescriptor(forKeyword: AppTermination.fourCharCode("spid"))?.int32Value,
               NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.dock" {
                closeWindowsInsteadOfQuitting()
                return .terminateCancel
            }
            return .terminateNow
        }

        // ⌘Q or the app menu.
        closeWindowsInsteadOfQuitting()
        return .terminateCancel
    }

    @objc func closeWindowsInsteadOfQuitting() {
        Log.app.info("Quit request without explicit intent; closing windows and staying in the menu bar")
        environment?.closeAllWindows()
    }

    @objc func openSettings() {
        environment?.showSettings()
    }

    @objc func reportBug() {
        environment?.openFeedback(.bug)
    }

    @objc func requestFeature() {
        environment?.openFeedback(.feature)
    }

    @objc func showSupport() {
        environment?.showSupport()
    }

    @objc func openRepository() {
        NSWorkspace.shared.open(SupportLinks.repositoryURL)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Launching the app again (Finder, Spotlight, Raycast…) opens Settings.
        environment?.showSettings()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        environment?.prepareForTermination()
    }
}

/// The single, explicit way to quit BarBarMan.
@MainActor
enum AppTermination {
    private(set) static var isExplicitQuitRequested = false

    static func quit() {
        isExplicitQuitRequested = true
        NSApp.terminate(nil)
    }

    nonisolated static func fourCharCode(_ code: String) -> UInt32 {
        code.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }
}

/// Agent apps have no visible main menu, but a menu is still needed so standard shortcuts
/// (⌘C/⌘V/⌘A, ⌘W, ⌘,) work inside BarBarMan's windows.
@MainActor
enum MainMenuBuilder {
    static func install(target: AppDelegate) {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: String(localized: "About BarBarMan"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let settings = appMenu.addItem(withTitle: String(localized: "Settings…"), action: #selector(AppDelegate.openSettings), keyEquivalent: ",")
        settings.target = target
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: String(localized: "Hide BarBarMan"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        // BarBarMan keeps running in the menu bar; quitting is done explicitly from Settings.
        let close = appMenu.addItem(withTitle: String(localized: "Close BarBarMan Windows"), action: #selector(AppDelegate.closeWindowsInsteadOfQuitting), keyEquivalent: "q")
        close.target = target
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: String(localized: "Edit"))
        editMenu.addItem(withTitle: String(localized: "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: String(localized: "Redo"), action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: String(localized: "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: String(localized: "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: String(localized: "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: String(localized: "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: String(localized: "Window"))
        windowMenu.addItem(withTitle: String(localized: "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: String(localized: "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)

        let helpItem = NSMenuItem()
        let helpMenu = NSMenu(title: String(localized: "Help"))
        helpMenu.addItem(withTitle: String(localized: "Report a Bug…"), action: #selector(AppDelegate.reportBug), keyEquivalent: "")
        helpMenu.addItem(withTitle: String(localized: "Request a Feature…"), action: #selector(AppDelegate.requestFeature), keyEquivalent: "")
        helpMenu.addItem(.separator())
        if SupportLinks.canSponsor {
            helpMenu.addItem(withTitle: String(localized: "Sponsor BarBarMan…"), action: #selector(AppDelegate.showSupport), keyEquivalent: "")
        }
        helpMenu.addItem(withTitle: String(localized: "BarBarMan on GitHub"), action: #selector(AppDelegate.openRepository), keyEquivalent: "")
        for item in helpMenu.items { item.target = target }
        helpItem.submenu = helpMenu
        mainMenu.addItem(helpItem)

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
        NSApp.helpMenu = helpMenu
    }
}
