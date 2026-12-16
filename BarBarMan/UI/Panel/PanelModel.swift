//
//  PanelModel.swift
//  BarBarMan
//

import AppKit
import Observation

@MainActor
@Observable
final class PanelModel {
    @ObservationIgnored unowned let environment: AppEnvironment

    var query = "" {
        didSet { if query != oldValue { selection = visibleItems.first?.identifier } }
    }
    /// Keyboard/hover selection.
    var selection: ItemIdentifier?
    var isEditing = false
    /// Drives the appear/disappear animation.
    var isPresented = false
    /// Incremented each time the panel opens (resets focus and scroll position).
    var presentationID = 0

    @ObservationIgnored var onClose: (() -> Void)?

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    var menuBar: MenuBarManager { environment.menuBar }
    var settings: AppSettings { environment.settings }
    var preferences: ItemPreferences { environment.preferences }
    var permissions: PermissionsManager { environment.permissions }
    var images: ItemImageCache { environment.images }

    var style: PanelStyle { settings.panelStyle }

    var allItems: [MenuBarItem] { menuBar.panelItems }

    var visibleItems: [MenuBarItem] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return allItems }
        return allItems.filter { item in
            var fields = [preferences.name(for: item), item.displayName]
            if let name = item.source?.name { fields.append(name) }
            if let bundleID = item.source?.bundleID { fields.append(bundleID) }
            if let title = item.axTitle { fields.append(title) }
            if let description = item.axDescription { fields.append(description) }
            return SearchIndex.matches(trimmed, in: fields)
        }
    }

    var useAppIcons: Bool {
        settings.iconMode == .appIcon || !(permissions.screenRecording || permissions.screenRecordingNeedsRelaunch)
    }

    func name(for item: MenuBarItem) -> String {
        preferences.name(for: item)
    }

    func isNew(_ item: MenuBarItem) -> Bool {
        preferences.newItems.contains(item.identifier)
    }

    func isOverflowing(_ item: MenuBarItem) -> Bool {
        menuBar.section(of: item) == .menuBar
    }

    func isBusy(_ item: MenuBarItem) -> Bool {
        menuBar.isBusy(item)
    }

    // MARK: Presentation

    func prepareForPresentation() {
        query = ""
        isEditing = false
        selection = nil
        presentationID += 1
    }

    // MARK: Actions

    func activate(_ item: MenuBarItem, button: ClickButton = .left, modifiers: NSEvent.ModifierFlags = []) {
        guard !isEditing else { return }
        onClose?()
        menuBar.activate(item, button: button, modifiers: modifiers)
    }

    func activateSelection(button: ClickButton = .left) {
        let items = visibleItems
        guard let item = items.first(where: { $0.identifier == selection }) ?? items.first else { return }
        activate(item, button: button)
    }

    /// Moves the keyboard selection; `columns` lets up/down jump whole rows.
    func moveSelection(by delta: Int) {
        let items = visibleItems
        guard !items.isEmpty else { return }
        guard let current = items.firstIndex(where: { $0.identifier == selection }) else {
            selection = items.first?.identifier
            return
        }
        let next = min(max(current + delta, 0), items.count - 1)
        selection = items[next].identifier
    }

    func pin(_ item: MenuBarItem) {
        menuBar.setSection(.menuBar, for: item)
    }

    func hide(_ item: MenuBarItem) {
        menuBar.setSection(.hidden, for: item)
    }

    func move(_ identifier: ItemIdentifier, before target: ItemIdentifier) {
        guard identifier != target else { return }
        preferences.movePanelItem(identifier, before: target)
    }

    func moveOverflowIntoPanel() {
        for item in menuBar.overflowingItems {
            menuBar.setSection(.panel, for: item)
        }
    }

    func openSettings(_ page: SettingsPage? = nil) {
        onClose?()
        environment.showSettings(page: page)
    }

    func requestPermission(_ kind: PermissionKind) {
        onClose?()
        environment.showSettings(page: .permissions)
        permissions.request(kind)
    }
}
