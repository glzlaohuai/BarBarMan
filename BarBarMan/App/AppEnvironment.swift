//
//  AppEnvironment.swift
//  BarBarMan
//
//  Composition root: owns every long-lived service and window controller.
//

import AppKit
import Observation
import os

@MainActor
final class AppEnvironment {
    let settings = AppSettings()
    let preferences = ItemPreferences()
    let permissions = PermissionsManager()
    let images = ItemImageCache()
    let loginItem = LoginItem()
    let rulesStore = RulesStore()
    let systemState = SystemState()

    let menuBar: MenuBarManager
    private(set) lazy var ruleEngine = RuleEngine(store: rulesStore, state: systemState, menuBar: menuBar)
    private(set) lazy var panel = PanelController(environment: self)
    private(set) lazy var settingsWindow = SettingsWindowController(environment: self)
    private(set) lazy var onboarding = OnboardingWindowController(environment: self)

    init() {
        menuBar = MenuBarManager(settings: settings, preferences: preferences, permissions: permissions, images: images)
    }

    func start() {
        permissions.refresh()
        menuBar.onMainClick = { [weak self] button in
            guard let self else { return }
            switch button {
            case .left: self.panel.toggle()
            case .right: self.showContextMenu()
            }
        }
        menuBar.onIdentifiersMigrated = { [weak self] mapping in
            self?.rulesStore.migrate(mapping)
        }
        menuBar.start()
        systemState.start()
        ruleEngine.start()
        observeChanges()
        #if DEBUG
        installDebugCommands()
        #endif

        if !settings.hasCompletedOnboarding || !permissions.accessibility {
            onboarding.show()
        }
        Log.app.info("BarBarMan started")
    }

    func prepareForTermination() {
        menuBar.prepareForTermination()
    }

    // MARK: Windows

    func showSettings(page: SettingsPage? = nil) {
        panel.close(animated: false)
        settingsWindow.show(page: page)
    }

    func showOnboarding() {
        panel.close(animated: false)
        onboarding.show()
    }

    /// Closes every BarBarMan window, minimized ones included; the app keeps running in the menu bar.
    func closeAllWindows() {
        panel.close(animated: false)
        for window in NSApp.windows where window.styleMask.contains(.titled) {
            if window.isMiniaturized {
                window.close()
            } else if window.isVisible {
                window.performClose(nil)
            }
        }
    }

    // MARK: Support & feedback

    /// Opens a new GitHub issue, pre-filled with BarBarMan's version and other non-personal details.
    func openFeedback(_ kind: FeedbackKind) {
        panel.close(animated: false)
        NSWorkspace.shared.open(kind.issueURL(systemInfo: SystemInfo(environment: self)))
    }

    func showSupport() {
        showSettings(page: .support)
    }

    // MARK: Context menu

    private func showContextMenu() {
        panel.close(animated: false)
        let menu = NSMenu()

        let open = NSMenuItem(title: String(localized: "Open Panel"), action: #selector(MenuTarget.openPanel), keyEquivalent: "")
        menu.addItem(open)
        menu.addItem(.separator())

        let pause = NSMenuItem(title: String(localized: "Show All Items in Menu Bar"), action: #selector(MenuTarget.togglePause), keyEquivalent: "")
        pause.state = menuBar.isPaused ? .on : .off
        menu.addItem(pause)

        let settingsItem = NSMenuItem(title: String(localized: "Settings…"), action: #selector(MenuTarget.openSettings), keyEquivalent: ",")
        menu.addItem(settingsItem)
        menu.addItem(.separator())

        let feedback = NSMenuItem(title: String(localized: "Send Feedback"), action: nil, keyEquivalent: "")
        let feedbackMenu = NSMenu()
        feedbackMenu.addItem(withTitle: String(localized: "Report a Bug…"), action: #selector(MenuTarget.reportBug), keyEquivalent: "")
        feedbackMenu.addItem(withTitle: String(localized: "Request a Feature…"), action: #selector(MenuTarget.requestFeature), keyEquivalent: "")
        feedback.submenu = feedbackMenu
        menu.addItem(feedback)
        if SupportLinks.canSponsor {
            menu.addItem(withTitle: String(localized: "Sponsor BarBarMan…"), action: #selector(MenuTarget.showSupport), keyEquivalent: "")
        }
        menu.addItem(.separator())

        let quit = NSMenuItem(title: String(localized: "Quit BarBarMan"), action: #selector(MenuTarget.quit), keyEquivalent: "q")
        menu.addItem(quit)

        let target = MenuTarget(environment: self)
        for item in menu.items + feedbackMenu.items { item.target = target }
        // Keep the target alive for the lifetime of the menu.
        objc_setAssociatedObject(menu, &MenuTarget.associationKey, target, .OBJC_ASSOCIATION_RETAIN)
        menuBar.controlItems.popUp(menu)
    }

    // MARK: Observation

    private func observeChanges() {
        observe({ self.settings.glyph }) { [weak self] glyph in
            self?.menuBar.controlItems.setGlyph(glyph)
        }
        observe({ self.permissions.accessibility }) { [weak self] _ in
            self?.menuBar.updateCollapseState()
            self?.menuBar.requestRefresh()
        }
        observe({ self.permissions.screenRecording }) { [weak self] _ in
            self?.menuBar.requestRefresh()
        }
    }

    /// Calls `onChange` every time the observed value changes.
    private func observe<Value: Equatable>(_ value: @escaping @MainActor () -> Value, onChange: @escaping @MainActor (Value) -> Void) {
        let initial = value()
        withObservationTracking {
            _ = value()
        } onChange: {
            Task { @MainActor [weak self] in
                let newValue = value()
                if newValue != initial { onChange(newValue) }
                self?.observe(value, onChange: onChange)
            }
        }
    }
}

/// Objective-C target for the status item's context menu.
@MainActor
private final class MenuTarget: NSObject {
    static var associationKey: UInt8 = 0
    weak var environment: AppEnvironment?

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    @objc func openPanel() { environment?.panel.show() }
    @objc func togglePause() {
        guard let environment else { return }
        environment.menuBar.setPaused(!environment.menuBar.isPaused)
    }
    @objc func openSettings() { environment?.showSettings() }
    @objc func reportBug() { environment?.openFeedback(.bug) }
    @objc func requestFeature() { environment?.openFeedback(.feature) }
    @objc func showSupport() { environment?.showSupport() }
    @objc func quit() { AppTermination.quit() }
}
