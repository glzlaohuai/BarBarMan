//
//  SystemInfo.swift
//  BarBarMan
//

import AppKit

/// Details attached to bug reports so problems can be reproduced. Deliberately non-personal: no
/// names of apps or menu bar items, no paths, no identifiers. Shown in full in Settings.
nonisolated struct SystemInfo: Sendable {
    let appVersion: String
    let macOSVersion: String
    /// Plain-text summary, one fact per line. Kept in English for the issue tracker.
    let report: String
}

extension SystemInfo {
    @MainActor
    init(environment: AppEnvironment) {
        let bundle = Bundle.main
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        appVersion = "\(version) (\(build))"

        let os = ProcessInfo.processInfo.operatingSystemVersion
        var macOS = "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
        if let osBuild = Self.sysctlString("kern.osversion") {
            macOS += " (\(osBuild))"
        }
        macOSVersion = macOS

        let mac = [Self.sysctlString("hw.model"), Self.sysctlString("machdep.cpu.brand_string")]
            .compactMap { $0 }
            .joined(separator: " · ")

        let screens = NSScreen.screens
        var displays = "\(screens.count)"
        if let main = screens.first {
            displays += " · main \(Int(main.frame.width))×\(Int(main.frame.height)) pt @\(Int(main.backingScaleFactor))x"
            if main.safeAreaInsets.top > 0 { displays += " · notch" }
        }

        let permissions = environment.permissions
        let menuBar = environment.menuBar
        let settings = environment.settings
        let rules = environment.rulesStore.rules
        func allowed(_ granted: Bool) -> String { granted ? "allowed" : "not allowed" }
        func onOff(_ value: Bool) -> String { value ? "on" : "off" }

        report = [
            "BarBarMan: \(appVersion)",
            "macOS: \(macOS)",
            "Mac: \(mac.isEmpty ? "unknown" : mac)",
            "Displays: \(displays)",
            "Language: \(bundle.preferredLocalizations.first ?? "?") (system: \(Locale.preferredLanguages.first ?? "?"))",
            "Permissions: Accessibility \(allowed(permissions.accessibility)) · Screen Recording \(allowed(permissions.screenRecording))",
            "Items: \(menuBar.menuBarItems.count) in menu bar · \(menuBar.panelItems.count) in panel · \(menuBar.hiddenItems.count) hidden"
                + (menuBar.isPaused ? " · collapsing paused" : ""),
            "Settings: \(settings.panelStyle.rawValue) panel · \(settings.iconMode.rawValue) icons · new items → \(settings.newItemPolicy.rawValue)"
                + " · tuck back after use \(onOff(settings.restoreAfterUse))",
            "Smart Rules: \(rules.filter(\.isEnabled).count) of \(rules.count) enabled",
            "Launch at login: \(onOff(environment.loginItem.isEnabled))",
        ].joined(separator: "\n")
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        let value = String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
        return value.isEmpty ? nil : value
    }
}
