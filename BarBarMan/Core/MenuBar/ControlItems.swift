//
//  ControlItems.swift
//  BarBarMan
//
//  BarBarMan owns two status items:
//
//      [ hidden items … ] [ separator ] [ pinned items … ] [ ◆ BarBarMan ] [ Control Center ] [ Clock ]
//
//  When collapsed, the separator grows to 10,000 pt, pushing everything on its left off the
//  screen. Those items live in the panel instead.
//

import AppKit
import os

@MainActor
final class ControlItems: NSObject {
    static let mainAutosaveName = "BarBarMan.Main"
    static let separatorAutosaveName = "BarBarMan.Separator"
    private static let collapsedLength: CGFloat = 10_000

    let main: NSStatusItem
    let separator: NSStatusItem
    private(set) var isCollapsed = false

    var onClick: ((ClickButton) -> Void)?

    init(glyph: MenuBarGlyph) {
        Self.seedPreferredPositionsIfNeeded()
        main = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        separator = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        main.autosaveName = Self.mainAutosaveName
        separator.autosaveName = Self.separatorAutosaveName

        if let button = main.button {
            button.image = GlyphRenderer.image(for: glyph)
            button.imagePosition = .imageOnly
            button.target = self
            button.action = #selector(mainButtonPressed(_:))
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
            button.toolTip = "BarBarMan"
            button.setAccessibilityLabel("BarBarMan")
        }
        if let button = separator.button {
            button.image = GlyphRenderer.divider()
            button.imagePosition = .imageOnly
            button.setAccessibilityLabel(String(localized: "BarBarMan Divider"))
        }
    }

    // MARK: State

    func setCollapsed(_ collapsed: Bool) {
        guard collapsed != isCollapsed else { return }
        isCollapsed = collapsed
        // Every status item write costs a little on macOS 26, so only write on change.
        separator.length = collapsed ? Self.collapsedLength : NSStatusItem.variableLength
        separator.button?.image = collapsed ? nil : GlyphRenderer.divider()
    }

    func setGlyph(_ glyph: MenuBarGlyph) {
        main.button?.image = GlyphRenderer.image(for: glyph)
    }

    func setHighlighted(_ highlighted: Bool) {
        main.button?.highlight(highlighted)
    }

    /// Frame of BarBarMan's icon in AppKit coordinates.
    var mainFrameAppKit: CGRect? {
        main.button?.window?.frame
    }

    var mainFrameQuartz: CGRect? {
        mainFrameAppKit.map(ScreenSpace.toQuartz)
    }

    var separatorFrameQuartz: CGRect? {
        (separator.button?.window?.frame).map(ScreenSpace.toQuartz)
    }

    /// Shows a menu anchored to BarBarMan's icon.
    func popUp(_ menu: NSMenu) {
        // Temporarily attaching the menu lets AppKit position and highlight it natively.
        main.menu = menu
        main.button?.performClick(nil)
        main.menu = nil
    }

    @objc private func mainButtonPressed(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isRight = event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true
        onClick?(isRight ? .right : .left)
    }

    // MARK: First launch placement

    /// On first launch, park both items immediately left of Control Center, i.e. to the right
    /// of every third-party item. Without this they would appear at the far left of the status
    /// area — often behind the camera housing, where nobody could click them.
    private static func seedPreferredPositionsIfNeeded() {
        let defaults = UserDefaults.standard
        let mainKey = "NSStatusItem Preferred Position \(mainAutosaveName)"
        let separatorKey = "NSStatusItem Preferred Position \(separatorAutosaveName)"
        guard defaults.object(forKey: mainKey) == nil || defaults.object(forKey: separatorKey) == nil else { return }

        var mainPosition = 180.0
        var separatorPosition = 190.0
        if let anchor = controlCenterAnchor() {
            mainPosition = anchor.right + (anchor.left - anchor.right) * 0.3
            separatorPosition = anchor.right + (anchor.left - anchor.right) * 0.7
        }
        defaults.set(mainPosition, forKey: mainKey)
        defaults.set(separatorPosition, forKey: separatorKey)
        Log.menuBar.info("Seeded positions main=\(mainPosition) separator=\(separatorPosition)")
    }

    /// Distances from the right screen edge to Control Center's right and left edges.
    private static func controlCenterAnchor() -> (right: Double, left: Double)? {
        let host = NSRunningApplication.runningApplications(withBundleIdentifier: MenuBarConstants.controlCenterBundleID)
            .first?.processIdentifier
        let windows = WindowList.menuBarItemWindows(hostPID: host)
        guard windows.count >= 2 else { return nil }
        let controlCenter = windows.first { ($0.title ?? "").hasPrefix("BentoBox") } ?? windows[windows.count - 2]
        let displays = CGDirectDisplayID.activeDisplays().map { CGDisplayBounds($0) }
        guard let display = displays.first(where: { $0.minX <= controlCenter.frame.midX && controlCenter.frame.midX <= $0.maxX }) else {
            return nil
        }
        return (Double(display.maxX - controlCenter.frame.maxX), Double(display.maxX - controlCenter.frame.minX))
    }
}
