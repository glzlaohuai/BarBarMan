//
//  PrivateAPI.swift
//  BarBarMan
//
//  A handful of system symbols that are either private or obsoleted in the
//  Swift overlay. They are resolved lazily at runtime so the app degrades
//  gracefully if a future macOS release removes them.
//

import CoreGraphics
import Darwin
import Foundation

nonisolated enum PrivateAPI {
    private static let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT

    private static func symbol(_ name: String) -> UnsafeMutableRawPointer? {
        if let sym = dlsym(defaultHandle, name) { return sym }
        let images = [
            "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics",
            "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
        ]
        for path in images {
            if let handle = dlopen(path, RTLD_LAZY), let sym = dlsym(handle, name) {
                return sym
            }
        }
        return nil
    }

    // MARK: Window capture

    typealias WindowListCreateImageFromArrayFunction =
        @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?

    /// `CGWindowListCreateImageFromArray` — obsoleted in the Swift overlay since macOS 15,
    /// but still the only API that can capture status item windows that sit off-screen.
    static let windowListCreateImageFromArray: WindowListCreateImageFromArrayFunction? = {
        symbol("CGWindowListCreateImageFromArray").map {
            unsafeBitCast($0, to: WindowListCreateImageFromArrayFunction.self)
        }
    }()

    // MARK: Cursor

    private typealias ConnectionIDFunction = @convention(c) () -> Int32
    private typealias SetConnectionPropertyFunction = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32

    /// Lets this background (non-frontmost) app hide and show the cursor, so synthetic
    /// menu bar moves don't visibly drag the pointer around.
    static func allowBackgroundCursorControl() {
        guard let connectionSymbol = symbol("CGSMainConnectionID") ?? symbol("_CGSDefaultConnection"),
              let setPropertySymbol = symbol("CGSSetConnectionProperty")
        else { return }
        let connection = unsafeBitCast(connectionSymbol, to: ConnectionIDFunction.self)()
        let setProperty = unsafeBitCast(setPropertySymbol, to: SetConnectionPropertyFunction.self)
        _ = setProperty(connection, connection, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }
}
