//
//  MenuTracker.swift
//  BarBarMan
//

import AppKit
import CoreGraphics

/// Watches for the menu, popover or panel an item opens after being clicked, and reports
/// when it goes away — that's our cue to tuck a temporarily shown item back into the panel.
@MainActor
struct MenuTracker {
    /// Processes whose windows count; `nil` means "anything that opens near the item".
    let pids: Set<pid_t>?
    let itemFrame: CGRect
    let baseline: Set<CGWindowID>

    init(pids: Set<pid_t>?, near itemFrame: CGRect) {
        self.pids = pids
        self.itemFrame = itemFrame
        self.baseline = Set(WindowList.onScreenWindows().map(\.windowID))
    }

    /// New on-screen windows (menus, popovers, panels) that belong to the item.
    private func openedWindows() -> [WindowInfo] {
        let me = ProcessInfo.processInfo.processIdentifier
        return WindowList.onScreenWindows().filter { window in
            guard !baseline.contains(window.windowID),
                  window.ownerPID != me,
                  window.alpha > 0.01,
                  window.frame.width > 4, window.frame.height > 4,
                  window.layer >= 3, window.layer < 1000
            else { return false }
            // Ignore other menu bar items (e.g. the privacy indicator appearing).
            if window.layer == WindowList.statusItemLevel && window.frame.height <= 50 && window.frame.minY <= itemFrame.minY + 2 {
                return false
            }
            if let pids {
                return pids.contains(window.ownerPID)
            }
            // Unknown owner: accept menus, or windows hanging just below the item.
            if window.layer == WindowList.popUpMenuLevel { return true }
            let nearTop = abs(window.frame.minY - itemFrame.maxY) < 60
            let nearX = window.frame.maxX > itemFrame.minX - 400 && window.frame.minX < itemFrame.maxX + 400
            return nearTop && nearX
        }
    }

    /// Waits for something to open. Returns `false` if nothing appeared (e.g. the click
    /// opened a regular window or toggled a setting).
    func waitForOpen(timeout: Duration) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while clock.now < deadline {
            if Task.isCancelled { return false }
            if !openedWindows().isEmpty { return true }
            try? await Task.sleep(for: .milliseconds(60))
        }
        return false
    }

    /// Waits until every window opened by the item has closed, or `limit` passes.
    func waitForClose(limit: Duration) async {
        let clock = ContinuousClock()
        let deadline = clock.now + limit
        var quietChecks = 0
        while !Task.isCancelled, clock.now < deadline {
            if openedWindows().isEmpty {
                quietChecks += 1
                // Require two consecutive quiet checks so submenu hand-offs don't count.
                if quietChecks >= 2 { return }
            } else {
                quietChecks = 0
            }
            try? await Task.sleep(for: .milliseconds(150))
        }
    }
}
