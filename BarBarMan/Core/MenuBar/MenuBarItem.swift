//
//  MenuBarItem.swift
//  BarBarMan
//

import AppKit

/// A stable identity for a menu bar item that survives relaunches:
/// `<bundle identifier>::<status item autosave name>`.
nonisolated struct ItemIdentifier: Hashable, Codable, Sendable, RawRepresentable, Comparable {
    let rawValue: String

    init(rawValue: String) { self.rawValue = rawValue }
    init(namespace: String, key: String) { self.rawValue = "\(namespace)::\(key)" }

    var namespace: String {
        rawValue.components(separatedBy: "::").first ?? rawValue
    }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// The app that owns a menu bar item.
nonisolated struct ItemSource: Hashable, Sendable {
    let pid: pid_t
    let bundleID: String?
    let name: String
    let bundleURL: URL?
    let isElectron: Bool

    var isControlCenter: Bool { bundleID == MenuBarConstants.controlCenterBundleID }
}

nonisolated enum ItemRole: Hashable, Sendable {
    /// A regular, movable item.
    case regular
    /// Items macOS pins in place (Clock, Control Center, the privacy indicator).
    case systemFixed
    /// BarBarMan's own icon.
    case ownMain
    /// BarBarMan's invisible separator.
    case ownSeparator
}

/// Where the user wants an item to live.
nonisolated enum ItemSection: String, Codable, Sendable, CaseIterable, Identifiable {
    /// Always visible in the menu bar.
    case menuBar
    /// Tucked away in the BarBarMan panel.
    case panel
    /// Hidden from both the menu bar and the panel.
    case hidden

    var id: String { rawValue }
}

nonisolated struct MenuBarItem: Identifiable, Hashable, Sendable {
    let windowID: CGWindowID
    /// Quartz global coordinates.
    var frame: CGRect
    let windowTitle: String?
    var isOnScreen: Bool
    var source: ItemSource?
    var axTitle: String?
    var axDescription: String?
    var axIdentifier: String?
    var identifier: ItemIdentifier
    var role: ItemRole
    /// A friendly name computed at scan time (custom names are applied by the UI).
    var displayName: String

    var id: CGWindowID { windowID }
    var isMovable: Bool { role == .regular }
}

nonisolated enum MenuBarConstants {
    static let controlCenterBundleID = "com.apple.controlcenter"
    static let textInputBundleID = "com.apple.TextInputMenuAgent"

    /// Window titles (autosave names) of Control Center items that macOS doesn't let users move.
    static func isFixedSystemTitle(_ title: String) -> Bool {
        title == "Clock" || title.hasPrefix("BentoBox") || title == "AudioVideoModule"
    }

    static func isFixedSystemAXIdentifier(_ identifier: String) -> Bool {
        identifier == "com.apple.menuextra.clock" || identifier == "com.apple.menuextra.controlcenter"
    }
}
