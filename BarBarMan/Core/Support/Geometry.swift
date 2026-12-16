//
//  Geometry.swift
//  BarBarMan
//

import AppKit
import CoreGraphics

/// Helpers for converting between AppKit's bottom-left global coordinate space and
/// the top-left space used by Quartz window services, CGEvent and Accessibility.
enum ScreenSpace {
    /// Height of the primary display (the one whose origin is 0,0).
    static var primaryHeight: CGFloat {
        NSScreen.screens.first?.frame.height ?? NSScreen.main?.frame.height ?? 0
    }

    static func toQuartz(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    static func toAppKit(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// The screen whose menu bar contains the given Quartz-space point/rect.
    static func screen(containingQuartzRect rect: CGRect) -> NSScreen? {
        let appKitRect = toAppKit(rect)
        let midX = appKitRect.midX
        return NSScreen.screens.first { $0.frame.minX <= midX && midX <= $0.frame.maxX }
            ?? NSScreen.screens.first { $0.frame.intersects(appKitRect) }
    }

    /// Height of the menu bar on a screen (taller on displays with a camera housing).
    static func menuBarHeight(for screen: NSScreen) -> CGFloat {
        let inset = screen.frame.maxY - screen.visibleFrame.maxY
        if inset > 0 { return inset }
        return max(screen.safeAreaInsets.top, NSStatusBar.system.thickness)
    }
}

nonisolated extension CGDirectDisplayID {
    static func activeDisplays() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        if CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 {
            var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
            if CGGetActiveDisplayList(count, &ids, &count) == .success {
                return Array(ids.prefix(Int(count)))
            }
        }
        // While the display sleeps the active list can be empty; online displays still describe the layout.
        count = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [CGMainDisplayID()] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [CGMainDisplayID()] }
        return Array(ids.prefix(Int(count)))
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    var isBuiltIn: Bool {
        guard let displayID else { return false }
        return CGDisplayIsBuiltin(displayID) != 0
    }
}
