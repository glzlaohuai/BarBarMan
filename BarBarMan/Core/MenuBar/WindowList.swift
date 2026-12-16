//
//  WindowList.swift
//  BarBarMan
//

import AppKit
import CoreGraphics

/// A lightweight, Sendable snapshot of one entry of `CGWindowListCopyWindowInfo`.
nonisolated struct WindowInfo: Hashable, Sendable {
    let windowID: CGWindowID
    /// Quartz global coordinates (origin at the top-left of the primary display).
    let frame: CGRect
    /// Only available with Screen Recording permission. For menu bar items this is the
    /// status item's autosave name (e.g. "Item-0", "Clock").
    let title: String?
    let ownerPID: pid_t
    let ownerName: String?
    let layer: Int
    let isOnScreen: Bool
    let alpha: Double

    init?(dictionary: [String: Any]) {
        guard let number = dictionary[kCGWindowNumber as String] as? NSNumber,
              let pid = dictionary[kCGWindowOwnerPID as String] as? NSNumber,
              let layer = dictionary[kCGWindowLayer as String] as? NSNumber,
              let bounds = dictionary[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary)
        else { return nil }
        self.windowID = number.uint32Value
        self.frame = frame
        self.ownerPID = pid.int32Value
        self.layer = layer.intValue
        self.title = dictionary[kCGWindowName as String] as? String
        self.ownerName = dictionary[kCGWindowOwnerName as String] as? String
        self.isOnScreen = (dictionary[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue ?? false
        self.alpha = (dictionary[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
    }
}

nonisolated enum WindowList {
    static let statusItemLevel = Int(CGWindowLevelForKey(.statusWindow))
    static let popUpMenuLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))

    static func copy(_ options: CGWindowListOption) -> [WindowInfo] {
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        return list.compactMap(WindowInfo.init(dictionary:))
    }

    static func allWindows() -> [WindowInfo] {
        copy([.optionAll, .excludeDesktopElements])
    }

    static func onScreenWindows() -> [WindowInfo] {
        copy([.optionOnScreenOnly, .excludeDesktopElements])
    }

    /// Every menu bar item window, sorted left to right.
    ///
    /// On macOS 26 all status item windows are hosted by Control Center, so when its PID is
    /// known we only accept windows it owns. Items pushed off-screen by the separator keep
    /// their y position, so they're still recognised as belonging to a menu bar.
    static func menuBarItemWindows(hostPID: pid_t?) -> [WindowInfo] {
        let tops = CGDirectDisplayID.activeDisplays().map { CGDisplayBounds($0).minY }
        return allWindows()
            .filter { window in
                guard window.layer == statusItemLevel,
                      window.frame.height >= 12, window.frame.height <= 64,
                      window.frame.width >= 1
                else { return false }
                if let hostPID, window.ownerPID != hostPID { return false }
                return tops.contains { abs($0 - window.frame.minY) < 2 }
            }
            .sorted { $0.frame.minX < $1.frame.minX }
    }
}
