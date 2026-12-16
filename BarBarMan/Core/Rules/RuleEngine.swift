//
//  RuleEngine.swift
//  BarBarMan
//

import Foundation
import Observation
import os

/// Persists the user's Smart Rules.
@MainActor
@Observable
final class RulesStore {
    private static let storageKey = "smartRules.v1"

    var rules: [SmartRule] {
        didSet { save() }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode([SmartRule].self, from: data) {
            rules = decoded
        } else {
            rules = []
        }
    }

    func upsert(_ rule: SmartRule) {
        if let index = rules.firstIndex(where: { $0.id == rule.id }) {
            rules[index] = rule
        } else {
            rules.append(rule)
        }
    }

    func delete(_ rule: SmartRule) {
        rules.removeAll { $0.id == rule.id }
    }

    func migrate(_ mapping: [ItemIdentifier: ItemIdentifier]) {
        guard rules.contains(where: { rule in rule.targets.contains { mapping[$0] != nil } }) else { return }
        rules = rules.map { rule in
            var updated = rule
            var seen = Set<ItemIdentifier>()
            updated.targets = rule.targets.map { mapping[$0] ?? $0 }.filter { seen.insert($0).inserted }
            return updated
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(rules) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

/// Re-evaluates every rule whenever the system state or the rules change, and asks the
/// menu bar manager to show the matching items.
@MainActor
final class RuleEngine {
    private let store: RulesStore
    private let state: SystemState
    private let menuBar: MenuBarManager
    private var evaluationTask: Task<Void, Never>?

    init(store: RulesStore, state: SystemState, menuBar: MenuBarManager) {
        self.store = store
        self.state = state
        self.menuBar = menuBar
    }

    func start() {
        track()
    }

    /// Items that the currently active rules want visible.
    private(set) var activeTargets: Set<ItemIdentifier> = []

    func isActive(_ rule: SmartRule) -> Bool {
        guard rule.isEnabled, !rule.conditions.isEmpty, !rule.targets.isEmpty else { return false }
        let results = rule.conditions.map(isSatisfied)
        return rule.matchAll ? results.allSatisfy { $0 } : results.contains(true)
    }

    func isSatisfied(_ condition: RuleCondition) -> Bool {
        switch condition.kind {
        case .batteryBelow(let percent):
            guard state.hasBattery, let level = state.batteryPercent else { return false }
            return level < percent
        case .power(let power):
            switch power {
            case .battery: return state.hasBattery && !state.isOnAdapter
            case .adapter: return state.isOnAdapter
            case .charging: return state.isCharging
            }
        case .wifiNetwork(let ssid):
            guard !ssid.isEmpty, let current = state.wifiSSID else { return false }
            return current.caseInsensitiveCompare(ssid) == .orderedSame
        case .appRunning(let bundleID, _):
            return !bundleID.isEmpty && state.runningBundleIDs.contains(bundleID)
        case .appFrontmost(let bundleID, _):
            return !bundleID.isEmpty && state.frontmostBundleID == bundleID
        case .externalDisplay(let connected):
            return state.externalDisplayConnected == connected
        case .timeRange(let start, let end, let weekdays):
            let calendar = Calendar.current
            let components = calendar.dateComponents([.hour, .minute, .weekday], from: state.now)
            let minutes = (components.hour ?? 0) * 60 + (components.minute ?? 0)
            guard weekdays.isEmpty || weekdays.contains(components.weekday ?? 0) else { return false }
            return start <= end ? (minutes >= start && minutes < end) : (minutes >= start || minutes < end)
        }
    }

    private func track() {
        let owner = WeakReference(self)
        withObservationTracking {
            evaluate()
        } onChange: {
            Task { @MainActor in
                owner.value?.scheduleEvaluation()
            }
        }
    }

    private func scheduleEvaluation() {
        evaluationTask?.cancel()
        evaluationTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.track()
        }
    }

    /// Reads all relevant state (registering observation) and applies the result.
    private func evaluate() {
        let rules = store.rules
        let needsWiFi = rules.contains { rule in
            rule.isEnabled && rule.conditions.contains { if case .wifiNetwork = $0.kind { true } else { false } }
        }
        state.setWiFiMonitoring(needsWiFi)

        var targets = Set<ItemIdentifier>()
        for rule in rules where isActive(rule) {
            targets.formUnion(rule.targets)
        }
        // Touch the menu bar's items so newly appearing items get re-evaluated.
        _ = menuBar.items.count
        activeTargets = targets
        let present = Set(menuBar.regularItems.map(\.identifier))
        menuBar.applyPromotions(targets.intersection(present))
        Log.rules.debug("Smart Rules evaluated: \(targets.count) target(s)")
    }
}
