//
//  PermissionsManager.swift
//  BarBarMan
//

import AppKit
import ApplicationServices
import CoreGraphics
import Observation

nonisolated enum PermissionKind: String, CaseIterable, Identifiable, Sendable {
    case accessibility
    case screenRecording

    var id: String { rawValue }

    var settingsURL: URL {
        switch self {
        case .accessibility:
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        case .screenRecording:
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        }
    }
}

/// Tracks the two privacy permissions BarBarMan relies on.
///
/// - Accessibility: identify which app owns each item and post the clicks/moves.
/// - Screen Recording: read item names and capture their live appearance.
@MainActor
@Observable
final class PermissionsManager {
    private(set) var accessibility = AXIsProcessTrusted()
    private(set) var screenRecording = CGPreflightScreenCaptureAccess()
    /// Screen Recording was granted in System Settings but only takes full effect after a relaunch.
    private(set) var screenRecordingNeedsRelaunch = false

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var pollingClients = 0
    @ObservationIgnored private var didRequestScreenRecording = false

    var allGranted: Bool { accessibility && screenRecording }

    func isGranted(_ kind: PermissionKind) -> Bool {
        switch kind {
        case .accessibility: accessibility
        case .screenRecording: screenRecording
        }
    }

    func refresh() {
        let ax = AXIsProcessTrusted()
        if ax != accessibility { accessibility = ax }

        let preflight = CGPreflightScreenCaptureAccess()
        if preflight != screenRecording { screenRecording = preflight }
        if !preflight, didRequestScreenRecording, Self.canReadWindowTitles() {
            // Granted, but CoreGraphics caches the old answer until relaunch.
            if !screenRecordingNeedsRelaunch { screenRecordingNeedsRelaunch = true }
        }
    }

    func request(_ kind: PermissionKind) {
        switch kind {
        case .accessibility:
            // macOS only shows its own prompt once; after that, take the user straight to the switch.
            let promptedKey = "didPromptForAccessibility"
            let alreadyPrompted = UserDefaults.standard.bool(forKey: promptedKey)
            let options = ["AXTrustedCheckOptionPrompt": !alreadyPrompted] as CFDictionary
            if !AXIsProcessTrustedWithOptions(options), alreadyPrompted {
                NSWorkspace.shared.open(kind.settingsURL)
            }
            UserDefaults.standard.set(true, forKey: promptedKey)
        case .screenRecording:
            let promptedKey = "didPromptForScreenRecording"
            let alreadyPrompted = UserDefaults.standard.bool(forKey: promptedKey)
            didRequestScreenRecording = true
            if !CGRequestScreenCaptureAccess(), alreadyPrompted {
                NSWorkspace.shared.open(kind.settingsURL)
            }
            UserDefaults.standard.set(true, forKey: promptedKey)
        }
        beginPolling()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(120))
            self?.endPolling()
        }
    }

    func openSettings(for kind: PermissionKind) {
        NSWorkspace.shared.open(kind.settingsURL)
    }

    /// Call while a UI that shows permission state is visible.
    func beginPolling() {
        pollingClients += 1
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func endPolling() {
        pollingClients = max(0, pollingClients - 1)
        if pollingClients == 0 {
            timer?.invalidate()
            timer = nil
        }
    }

    /// Window titles of other processes are only visible with Screen Recording access.
    nonisolated private static func canReadWindowTitles() -> Bool {
        WindowList.allWindows().contains { $0.layer == WindowList.statusItemLevel && !($0.title ?? "").isEmpty && $0.ownerPID != getpid() }
    }

    static func relaunch() {
        let path = Bundle.main.bundleURL.path
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.6; /usr/bin/open \"\(path)\""]
        try? task.run()
        AppTermination.quit()
    }
}
