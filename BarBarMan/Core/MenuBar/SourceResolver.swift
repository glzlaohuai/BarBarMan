//
//  SourceResolver.swift
//  BarBarMan
//
//  On macOS 26 every status item window is owned by Control Center, so the window list
//  alone can't tell us which app an item belongs to. Each app still publishes its items
//  through Accessibility (`AXExtrasMenuBar`), and their frames line up with the windows.
//

import AppKit
import ApplicationServices

/// One `AXMenuBarItem` published by an app's extras menu bar.
nonisolated struct AXMenuExtra: @unchecked Sendable {
    let element: AXUIElement
    let pid: pid_t
    /// Quartz global coordinates.
    let frame: CGRect
    let title: String?
    let descriptionText: String?
    let help: String?
    let identifier: String?
}

/// Sendable snapshot of an `NSRunningApplication`.
nonisolated struct RunningAppSnapshot: Hashable, Sendable {
    let pid: pid_t
    let bundleID: String?
    let name: String
    let bundleURL: URL?
}

nonisolated enum AXBridge {
    private static let extrasMenuBarAttribute = "AXExtrasMenuBar" as CFString

    /// Reads all extras menu bar items of an app. Returns an empty array for apps without any.
    static func extras(pid: pid_t, timeout: Float) -> [AXMenuExtra] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, timeout)

        var barValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, extrasMenuBarAttribute, &barValue) == .success,
              let barValue, CFGetTypeID(barValue) == AXUIElementGetTypeID()
        else { return [] }
        let bar = barValue as! AXUIElement // swiftlint:disable:this force_cast
        AXUIElementSetMessagingTimeout(bar, timeout)

        var childrenValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(bar, kAXChildrenAttribute as CFString, &childrenValue) == .success,
              let children = childrenValue as? [AXUIElement]
        else { return [] }

        let attributes = [
            kAXPositionAttribute, kAXSizeAttribute, kAXTitleAttribute,
            kAXDescriptionAttribute, kAXHelpAttribute, kAXIdentifierAttribute,
        ] as CFArray

        return children.compactMap { element in
            AXUIElementSetMessagingTimeout(element, timeout)
            var valuesRef: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(element, attributes, AXCopyMultipleAttributeOptions(rawValue: 0), &valuesRef) == .success,
                  let values = valuesRef as? [AnyObject], values.count == 6,
                  let position = point(values[0]), let size = size(values[1]),
                  size.width > 0, size.height > 0
            else { return nil }
            return AXMenuExtra(
                element: element,
                pid: pid,
                frame: CGRect(origin: position, size: size),
                title: nonEmpty(values[2] as? String),
                descriptionText: nonEmpty(values[3] as? String),
                help: nonEmpty(values[4] as? String),
                identifier: nonEmpty(values[5] as? String)
            )
        }
    }

    /// Sends `AXPress` without waiting for the reply. Menu-based items block the reply until
    /// their menu closes, so we use a tiny timeout and run off the main thread.
    static func press(_ element: AXUIElement) async {
        let box = UncheckedBox(element)
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInteractive).async {
                AXUIElementSetMessagingTimeout(box.value, 0.2)
                _ = AXUIElementPerformAction(box.value, kAXPressAction as CFString)
                continuation.resume()
            }
        }
    }

    private static func point(_ value: AnyObject) -> CGPoint? {
        guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(value as! AXValue, .cgPoint, &point) ? point : nil // swiftlint:disable:this force_cast
    }

    private static func size(_ value: AnyObject) -> CGSize? {
        guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(value as! AXValue, .cgSize, &size) ? size : nil // swiftlint:disable:this force_cast
    }

    private static func nonEmpty(_ string: String?) -> String? {
        guard let string, !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return string
    }
}

nonisolated final class UncheckedBox<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}

/// A weak reference that can cross concurrency boundaries (only dereferenced on the main actor).
nonisolated final class WeakReference<Object: AnyObject>: @unchecked Sendable {
    weak var value: Object?
    init(_ value: Object) { self.value = value }
}

nonisolated enum SourceResolver {
    /// Queries every candidate app concurrently. Apps that don't answer within `timeout`
    /// (hung, or not AX-enabled) are skipped.
    static func collectExtras(from apps: [RunningAppSnapshot], timeout: Float = 0.3) async -> [AXMenuExtra] {
        guard !apps.isEmpty else { return [] }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let results = LockedArray<[AXMenuExtra]>(repeating: [], count: apps.count)
                DispatchQueue.concurrentPerform(iterations: apps.count) { index in
                    results.set(index, AXBridge.extras(pid: apps[index].pid, timeout: timeout))
                }
                continuation.resume(returning: results.values.flatMap { $0 })
            }
        }
    }

    /// Pairs status item windows with AX elements whose horizontal centre lies inside the window.
    static func match(windows: [WindowInfo], extras: [AXMenuExtra]) -> [CGWindowID: AXMenuExtra] {
        var result: [CGWindowID: AXMenuExtra] = [:]
        var used = Set<Int>()
        for window in windows {
            var best: (index: Int, distance: CGFloat)?
            for (index, extra) in extras.enumerated() where !used.contains(index) {
                let centerX = extra.frame.midX
                guard centerX >= window.frame.minX - 1, centerX <= window.frame.maxX + 1,
                      abs(extra.frame.midY - window.frame.midY) < 24
                else { continue }
                let distance = abs(centerX - window.frame.midX)
                if best == nil || distance < best!.distance {
                    best = (index, distance)
                }
            }
            if let best {
                result[window.windowID] = extras[best.index]
                used.insert(best.index)
            }
        }
        return result
    }

    static func isElectronApp(at url: URL?) -> Bool {
        guard let url else { return false }
        let framework = url.appendingPathComponent("Contents/Frameworks/Electron Framework.framework")
        return FileManager.default.fileExists(atPath: framework.path)
    }
}

/// A tiny lock-protected array used to gather results from `concurrentPerform`.
nonisolated final class LockedArray<Element>: @unchecked Sendable {
    private var storage: [Element]
    private let lock = NSLock()

    init(repeating value: Element, count: Int) {
        storage = Array(repeating: value, count: count)
    }

    func set(_ index: Int, _ value: Element) {
        lock.lock()
        storage[index] = value
        lock.unlock()
    }

    var values: [Element] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}
