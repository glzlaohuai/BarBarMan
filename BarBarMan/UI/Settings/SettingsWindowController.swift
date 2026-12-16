//
//  SettingsWindowController.swift
//  BarBarMan
//

import AppKit
import Observation
import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable, Hashable {
    case general
    case appearance
    case layout
    case rules
    case permissions
    case about

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .layout: "Layout"
        case .rules: "Smart Rules"
        case .permissions: "Permissions"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .appearance: "paintbrush.fill"
        case .layout: "menubar.rectangle"
        case .rules: "wand.and.stars"
        case .permissions: "lock.shield.fill"
        case .about: "info.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .general: .gray
        case .appearance: .pink
        case .layout: .blue
        case .rules: .purple
        case .permissions: .green
        case .about: .indigo
        }
    }
}

@MainActor
@Observable
final class SettingsNavigation {
    var selection: SettingsPage? = .general
}

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private unowned let environment: AppEnvironment
    let navigation = SettingsNavigation()
    private var window: NSWindow?

    init(environment: AppEnvironment) {
        self.environment = environment
        super.init()
    }

    func show(page: SettingsPage? = nil) {
        if let page { navigation.selection = page }
        let isNew = window == nil
        let window = makeWindowIfNeeded()
        AppActivation.shared.windowWillShow()
        if isNew { window.center() }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        environment.permissions.beginPolling()
        environment.loginItem.refresh()
        environment.menuBar.requestRefresh()
        environment.menuBar.captureImages(force: true)
    }

    private func makeWindowIfNeeded() -> NSWindow {
        if let window { return window }
        let root = SettingsRootView(environment: environment, navigation: navigation)
        let controller = NSHostingController(rootView: root)
        let window = NSWindow(contentViewController: controller)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.title = String(localized: "BarBarMan Settings")
        window.titlebarAppearsTransparent = true
        window.toolbarStyle = .unified
        window.setContentSize(NSSize(width: 820, height: 600))
        window.contentMinSize = NSSize(width: 760, height: 520)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.identifier = NSUserInterfaceItemIdentifier("BarBarMan.Settings")
        window.setFrameAutosaveName("BarBarManSettings")
        self.window = window
        return window
    }

    func windowWillClose(_ notification: Notification) {
        environment.permissions.endPolling()
        AppActivation.shared.windowDidClose()
    }
}

/// Shows BarBarMan in the Dock and app switcher while one of its windows is open.
@MainActor
final class AppActivation {
    static let shared = AppActivation()
    private var openWindows = 0

    func windowWillShow() {
        openWindows += 1
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
    }

    func windowDidClose() {
        openWindows = max(0, openWindows - 1)
        guard openWindows == 0 else { return }
        DispatchQueue.main.async {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}

struct SettingsRootView: View {
    let environment: AppEnvironment
    @Bindable var navigation: SettingsNavigation

    var body: some View {
        NavigationSplitView {
            List(SettingsPage.allCases, selection: $navigation.selection) { page in
                NavigationLink(value: page) {
                    Label {
                        Text(page.title)
                    } icon: {
                        SymbolBadge(symbol: page.symbol, color: page.color, size: 22)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 210, max: 260)
        } detail: {
            detail(for: navigation.selection ?? .general)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func detail(for page: SettingsPage) -> some View {
        Group {
            switch page {
            case .general: GeneralSettingsView(environment: environment)
            case .appearance: AppearanceSettingsView(environment: environment)
            case .layout: LayoutSettingsView(environment: environment)
            case .rules: RulesSettingsView(environment: environment)
            case .permissions: PermissionsSettingsView(environment: environment)
            case .about: AboutSettingsView(environment: environment)
            }
        }
        .navigationTitle(page.title)
    }
}
