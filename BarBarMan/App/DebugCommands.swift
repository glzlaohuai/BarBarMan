//
//  DebugCommands.swift
//  BarBarMan
//
//  Debug builds only: lets scripts drive the app for automated visual checks, e.g.
//
//      swift -e 'import Foundation; DistributedNotificationCenter.default().postNotificationName(
//          .init("com.hiimobapps.BarBarMan.debug"), object: "panel", userInfo: nil, deliverImmediately: true)'
//

#if DEBUG
import AppKit
import Foundation
import os

extension AppEnvironment {
    func installDebugCommands() {
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.hiimobapps.BarBarMan.debug"),
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let command = notification.object as? String ?? ""
            MainActor.assumeIsolated { self?.handleDebugCommand(command) }
        }
    }

    private func handleDebugCommand(_ command: String) {
        let parts = command.split(separator: ":", maxSplits: 1).map(String.init)
        let argument = parts.count > 1 ? parts[1] : ""
        Log.app.debug("Debug command: \(command)")
        switch parts.first ?? "" {
        case "panel":
            panel.show()
        case "close":
            panel.close()
        case "settings":
            showSettings(page: SettingsPage(rawValue: argument))
        case "onboarding":
            showOnboarding()
        case "style":
            if let style = PanelStyle(rawValue: argument) { settings.panelStyle = style }
        case "query":
            panel.model.query = argument
        case "activate":
            if let item = menuBar.regularItems.first(where: { $0.identifier.rawValue.localizedCaseInsensitiveContains(argument) || $0.displayName.localizedCaseInsensitiveContains(argument) }) {
                menuBar.activate(item)
            }
        case "section":
            // section:<menuBar|panel|hidden>:<identifier substring>
            let pieces = argument.split(separator: ":", maxSplits: 1).map(String.init)
            if pieces.count == 2, let section = ItemSection(rawValue: pieces[0]),
               let item = menuBar.regularItems.first(where: { $0.identifier.rawValue.localizedCaseInsensitiveContains(pieces[1]) }) {
                menuBar.setSection(section, for: item)
            }
        case "terminate":
            // Same path as ⌘Q: should close windows and keep running.
            NSApp.terminate(nil)
        case "quit":
            AppTermination.quit()
        case "dump":
            dumpState(to: argument.isEmpty ? "/tmp/barbarman-state.json" : argument)
        case "snapshot":
            // snapshot:<panel|settings|onboarding>:<path>
            let pieces = argument.split(separator: ":", maxSplits: 1).map(String.init)
            guard pieces.count == 2 else { return }
            snapshotWindow(named: pieces[0], to: pieces[1])
        default:
            Log.app.error("Unknown debug command \(command)")
        }
    }

    private func snapshotWindow(named name: String, to path: String) {
        let window = NSApp.windows.first { window in
            switch name {
            case "panel": window is FloatingPanel
            case "settings": window.identifier?.rawValue == "BarBarMan.Settings"
            case "onboarding": window.identifier?.rawValue == "BarBarMan.Onboarding"
            default: false
            }
        }
        guard let window else { return }
        // Prefer the WindowServer's own rendering (includes Liquid Glass); fall back to AppKit drawing.
        var image: CGImage?
        if let create = PrivateAPI.windowListCreateImageFromArray {
            var pointers: [UnsafeRawPointer?] = [UnsafeRawPointer(bitPattern: UInt(window.windowNumber))]
            if let array = CFArrayCreate(nil, &pointers, 1, nil) {
                image = create(.null, array, CGWindowImageOption([.boundsIgnoreFraming, .bestResolution]).rawValue)?.takeRetainedValue()
            }
        }
        let rep: NSBitmapImageRep
        if let image {
            rep = NSBitmapImageRep(cgImage: image)
        } else if let view = window.contentView?.superview ?? window.contentView,
                  let cached = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: cached)
            rep = cached
        } else {
            return
        }
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    private func dumpState(to path: String) {
        let items: [[String: Any]] = menuBar.items.map { item in
            [
                "windowID": item.windowID,
                "identifier": item.identifier.rawValue,
                "name": preferences.name(for: item),
                "role": String(describing: item.role),
                "section": item.role == .regular ? menuBar.section(of: item).rawValue : "-",
                "visible": menuBar.isActuallyVisible(item),
                "x": item.frame.minX,
                "width": item.frame.width,
                "onScreen": item.isOnScreen,
                "app": item.source?.name ?? "?",
                "hasImage": images.entry(for: item.identifier) != nil,
            ]
        }
        let state: [String: Any] = [
            "items": items,
            "panelItems": menuBar.panelItems.map { preferences.name(for: $0) },
            "busy": menuBar.busyWindows.map { Int($0) },
            "transient": preferences.transientItems.map(\.rawValue),
            "promoted": menuBar.promotedItems.map(\.rawValue),
            "collapsed": menuBar.controlItems.isCollapsed,
            "accessibility": permissions.accessibility,
            "screenRecording": permissions.screenRecording,
            "onboarded": settings.hasCompletedOnboarding,
            "panelWindow": NSApp.windows.compactMap { window -> String? in
                guard window is FloatingPanel else { return nil }
                return "frame=\(window.frame) alpha=\(window.alphaValue) visible=\(window.isVisible) key=\(window.isKeyWindow)"
            },
            "panelPresented": panel.model.isPresented,
            "activationPolicy": NSApp.activationPolicy() == .regular ? "regular" : NSApp.activationPolicy() == .accessory ? "accessory" : "prohibited",
            "appWindows": NSApp.windows.map { window in
                "\(type(of: window)) titled=\(window.styleMask.contains(.titled)) visible=\(window.isVisible) mini=\(window.isMiniaturized) title=\(window.title)"
            },
            "feedbackURLs": [FeedbackKind.bug, .feature].map { $0.issueURL(systemInfo: SystemInfo(environment: self)).absoluteString },
            "systemInfo": SystemInfo(environment: self).report,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: URL(fileURLWithPath: path))
        }
    }
}
#endif
