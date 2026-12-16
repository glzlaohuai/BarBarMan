//
//  SystemState.swift
//  BarBarMan
//
//  Live system facts that Smart Rules can react to.
//

import AppKit
import CoreLocation
import CoreWLAN
import IOKit.ps
import Network
import Observation

@MainActor
@Observable
final class SystemState: NSObject {
    private(set) var hasBattery = false
    private(set) var batteryPercent: Int?
    private(set) var isCharging = false
    private(set) var isOnAdapter = true
    private(set) var wifiSSID: String?
    private(set) var runningBundleIDs: Set<String> = []
    private(set) var frontmostBundleID: String?
    private(set) var externalDisplayConnected = false
    private(set) var now = Date()
    private(set) var locationAuthorization: CLAuthorizationStatus = .notDetermined

    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var clock: Timer?
    @ObservationIgnored private var wifiTimer: Timer?
    @ObservationIgnored private var pathMonitor: NWPathMonitor?
    @ObservationIgnored private let locationManager = CLLocationManager()
    @ObservationIgnored private var powerSource: CFRunLoopSource?

    func start() {
        readPower()
        readApps()
        readDisplays()
        locationManager.delegate = self
        locationAuthorization = locationManager.authorizationStatus

        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let state = Unmanaged<SystemState>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { state.readPower() }
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            powerSource = source
        }

        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didActivateApplicationNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.readApps() }
            })
        }
        observers.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.readPower()
                self?.readWiFi()
                self?.tick()
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.readDisplays() }
        })

        clock = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tick()
                self?.readPower()
            }
        }
        clock?.tolerance = 5
    }

    private func tick() {
        now = Date()
    }

    // MARK: Power

    func readPower() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return }
        var foundBattery = false
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  (description[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType
            else { continue }
            foundBattery = true
            let current = description[kIOPSCurrentCapacityKey] as? Int ?? 0
            let maximum = max(1, description[kIOPSMaxCapacityKey] as? Int ?? 100)
            let percent = Int((Double(current) / Double(maximum) * 100).rounded())
            if batteryPercent != percent { batteryPercent = percent }
            let charging = description[kIOPSIsChargingKey] as? Bool ?? false
            if isCharging != charging { isCharging = charging }
            let adapter = (description[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            if isOnAdapter != adapter { isOnAdapter = adapter }
        }
        if hasBattery != foundBattery { hasBattery = foundBattery }
    }

    // MARK: Apps & displays

    private func readApps() {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        if running != runningBundleIDs { runningBundleIDs = running }
        let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        if frontmost != frontmostBundleID { frontmostBundleID = frontmost }
    }

    private func readDisplays() {
        let external = NSScreen.screens.contains { !$0.isBuiltIn }
        if external != externalDisplayConnected { externalDisplayConnected = external }
    }

    // MARK: Wi-Fi

    /// Wi-Fi names are only readable with Location Services access, so this is opt-in:
    /// it starts once a rule actually needs it.
    func setWiFiMonitoring(_ enabled: Bool) {
        if enabled {
            guard wifiTimer == nil else { return }
            readWiFi()
            wifiTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.readWiFi() }
            }
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { [weak self] _ in
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1.5))
                    self?.readWiFi()
                }
            }
            monitor.start(queue: .global(qos: .utility))
            pathMonitor = monitor
        } else {
            wifiTimer?.invalidate()
            wifiTimer = nil
            pathMonitor?.cancel()
            pathMonitor = nil
        }
    }

    func readWiFi() {
        let ssid = CWWiFiClient.shared().interface()?.ssid()
        if ssid != wifiSSID { wifiSSID = ssid }
    }

    func requestLocationAccess() {
        if locationManager.authorizationStatus == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
        } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }

    var canReadWiFiName: Bool {
        locationAuthorization == .authorizedAlways || locationAuthorization == .authorized
    }
}

extension SystemState: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.locationAuthorization = status
            self.readWiFi()
        }
    }
}
