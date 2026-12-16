//
//  AppSettings.swift
//  BarBarMan
//

import Foundation
import Observation

nonisolated enum PanelStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case grid
    case list
    case bar

    var id: String { rawValue }
}

nonisolated enum IconMode: String, CaseIterable, Identifiable, Codable, Sendable {
    /// Live snapshots of the real menu bar items (needs Screen Recording).
    case live
    /// The owning app's icon.
    case appIcon

    var id: String { rawValue }
}

nonisolated enum NewItemPolicy: String, CaseIterable, Identifiable, Codable, Sendable {
    case panel
    case menuBar

    var id: String { rawValue }
}

nonisolated enum MenuBarGlyph: String, CaseIterable, Identifiable, Codable, Sendable {
    case capsule
    case grid
    case stack
    case chevron

    var id: String { rawValue }
}

/// User preferences, persisted in `UserDefaults`.
@MainActor
@Observable
final class AppSettings {
    private enum Key {
        static let panelStyle = "panelStyle"
        static let showLabels = "showLabels"
        static let iconMode = "iconMode"
        static let liveRefresh = "liveRefresh"
        static let newItemPolicy = "newItemPolicy"
        static let glyph = "menuBarGlyph"
        static let hasCompletedOnboarding = "hasCompletedOnboarding"
        static let restoreAfterUse = "restoreAfterUse"
    }

    @ObservationIgnored private let defaults: UserDefaults

    var panelStyle: PanelStyle {
        didSet { defaults.set(panelStyle.rawValue, forKey: Key.panelStyle) }
    }

    var showLabels: Bool {
        didSet { defaults.set(showLabels, forKey: Key.showLabels) }
    }

    var iconMode: IconMode {
        didSet { defaults.set(iconMode.rawValue, forKey: Key.iconMode) }
    }

    /// Re-capture icons every few seconds while the panel is open.
    var liveRefresh: Bool {
        didSet { defaults.set(liveRefresh, forKey: Key.liveRefresh) }
    }

    var newItemPolicy: NewItemPolicy {
        didSet { defaults.set(newItemPolicy.rawValue, forKey: Key.newItemPolicy) }
    }

    var glyph: MenuBarGlyph {
        didSet { defaults.set(glyph.rawValue, forKey: Key.glyph) }
    }

    var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Key.hasCompletedOnboarding) }
    }

    /// Put an item back into the panel once its menu closes.
    var restoreAfterUse: Bool {
        didSet { defaults.set(restoreAfterUse, forKey: Key.restoreAfterUse) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.showLabels: true,
            Key.liveRefresh: true,
            Key.restoreAfterUse: true,
        ])
        panelStyle = PanelStyle(rawValue: defaults.string(forKey: Key.panelStyle) ?? "") ?? .grid
        showLabels = defaults.bool(forKey: Key.showLabels)
        iconMode = IconMode(rawValue: defaults.string(forKey: Key.iconMode) ?? "") ?? .live
        liveRefresh = defaults.bool(forKey: Key.liveRefresh)
        newItemPolicy = NewItemPolicy(rawValue: defaults.string(forKey: Key.newItemPolicy) ?? "") ?? .panel
        glyph = MenuBarGlyph(rawValue: defaults.string(forKey: Key.glyph) ?? "") ?? .capsule
        hasCompletedOnboarding = defaults.bool(forKey: Key.hasCompletedOnboarding)
        restoreAfterUse = defaults.bool(forKey: Key.restoreAfterUse)
    }
}
