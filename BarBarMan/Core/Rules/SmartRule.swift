//
//  SmartRule.swift
//  BarBarMan
//

import Foundation

/// "When these conditions are met, show these items in the menu bar."
nonisolated struct SmartRule: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var isEnabled = true
    var targets: [ItemIdentifier] = []
    /// `true`: every condition must hold. `false`: any one is enough.
    var matchAll = true
    var conditions: [RuleCondition] = []
}

nonisolated struct RuleCondition: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var kind: Kind

    enum Kind: Codable, Hashable, Sendable {
        case batteryBelow(percent: Int)
        case power(PowerState)
        case wifiNetwork(ssid: String)
        case appRunning(bundleID: String, name: String)
        case appFrontmost(bundleID: String, name: String)
        case externalDisplay(connected: Bool)
        /// Minutes since midnight; `weekdays` uses Calendar numbering (1 = Sunday … 7 = Saturday).
        case timeRange(start: Int, end: Int, weekdays: Set<Int>)
    }

    init(_ kind: Kind) {
        self.kind = kind
    }

    var category: Category {
        switch kind {
        case .batteryBelow: .battery
        case .power: .power
        case .wifiNetwork: .wifi
        case .appRunning: .appRunning
        case .appFrontmost: .appFrontmost
        case .externalDisplay: .display
        case .timeRange: .time
        }
    }

    enum Category: String, CaseIterable, Identifiable, Sendable {
        case battery, power, wifi, appRunning, appFrontmost, display, time

        var id: String { rawValue }

        var symbol: String {
            switch self {
            case .battery: "battery.25percent"
            case .power: "powerplug.fill"
            case .wifi: "wifi"
            case .appRunning: "app.badge.checkmark"
            case .appFrontmost: "macwindow.on.rectangle"
            case .display: "display.2"
            case .time: "clock.fill"
            }
        }

        var defaultCondition: RuleCondition {
            switch self {
            case .battery: RuleCondition(.batteryBelow(percent: 20))
            case .power: RuleCondition(.power(.battery))
            case .wifi: RuleCondition(.wifiNetwork(ssid: ""))
            case .appRunning: RuleCondition(.appRunning(bundleID: "", name: ""))
            case .appFrontmost: RuleCondition(.appFrontmost(bundleID: "", name: ""))
            case .display: RuleCondition(.externalDisplay(connected: true))
            case .time: RuleCondition(.timeRange(start: 9 * 60, end: 18 * 60, weekdays: [2, 3, 4, 5, 6]))
            }
        }
    }
}

nonisolated enum PowerState: String, Codable, CaseIterable, Identifiable, Sendable {
    case battery
    case adapter
    case charging

    var id: String { rawValue }
}
