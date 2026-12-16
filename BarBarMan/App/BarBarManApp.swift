//
//  BarBarManApp.swift
//  BarBarMan
//
//  BarBarMan is an agent app (LSUIElement): it lives in the menu bar and manages its own
//  windows through AppKit controllers that host SwiftUI views.
//

import AppKit

@main
enum BarBarManMain {
    private static let delegate = AppDelegate()

    static func main() {
        let application = NSApplication.shared
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
    }
}
