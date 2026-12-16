//
//  ItemPreferences.swift
//  BarBarMan
//

import Foundation
import Observation

/// Per-item choices: custom names, panel order, hidden items, and bookkeeping for
/// "new" badges and items that are only temporarily in the menu bar.
@MainActor
@Observable
final class ItemPreferences {
    private struct Snapshot: Codable {
        var hiddenFromPanel: [String] = []
        var customNames: [String: String] = [:]
        var panelOrder: [String] = []
        var knownItems: [String] = []
        var newItems: [String] = []
        var transientItems: [String] = []
    }

    private static let storageKey = "itemPreferences.v1"
    @ObservationIgnored private let defaults: UserDefaults

    /// Items the user hid from both the menu bar and the panel.
    var hiddenFromPanel: Set<ItemIdentifier> = [] { didSet { save() } }
    var customNames: [ItemIdentifier: String] = [:] { didSet { save() } }
    /// The user's preferred panel order. Unknown items are appended in menu bar order.
    var panelOrder: [ItemIdentifier] = [] { didSet { save() } }
    /// Every item BarBarMan has ever seen (used to detect new ones).
    var knownItems: Set<ItemIdentifier> = [] { didSet { save() } }
    /// Items that appeared after setup and haven't been opened yet.
    var newItems: Set<ItemIdentifier> = [] { didSet { save() } }
    /// Items currently shown in the menu bar only temporarily (after a click or by a rule).
    /// Persisted so a crash or quit never leaves them stranded in the menu bar.
    var transientItems: Set<ItemIdentifier> = [] { didSet { save() } }

    @ObservationIgnored private var isLoading = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    func name(for item: MenuBarItem) -> String {
        if let custom = customNames[item.identifier], !custom.isEmpty { return custom }
        return item.displayName
    }

    func setCustomName(_ name: String?, for identifier: ItemIdentifier) {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            customNames.removeValue(forKey: identifier)
        } else {
            customNames[identifier] = trimmed
        }
    }

    /// Sorts items by the saved panel order, appending unknown ones in their current order.
    func sortedForPanel(_ items: [MenuBarItem]) -> [MenuBarItem] {
        let rank = Dictionary(uniqueKeysWithValues: panelOrder.enumerated().map { ($1, $0) })
        return items.enumerated().sorted { lhs, rhs in
            let l = rank[lhs.element.identifier], r = rank[rhs.element.identifier]
            switch (l, r) {
            case let (l?, r?): return l < r
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return lhs.offset < rhs.offset
            }
        }.map(\.element)
    }

    /// Makes sure every given item has a slot in the panel order.
    func registerPanelOrder(_ items: [MenuBarItem]) {
        let existing = Set(panelOrder)
        let missing = items.map(\.identifier).filter { !existing.contains($0) }
        guard !missing.isEmpty else { return }
        panelOrder.append(contentsOf: missing)
    }

    func movePanelItem(_ identifier: ItemIdentifier, before target: ItemIdentifier?) {
        var order = panelOrder
        order.removeAll { $0 == identifier }
        if let target, let index = order.firstIndex(of: target) {
            order.insert(identifier, at: index)
        } else {
            order.append(identifier)
        }
        panelOrder = order
    }

    /// Whether anything user-visible is stored for an identifier.
    func hasData(for identifier: ItemIdentifier) -> Bool {
        hiddenFromPanel.contains(identifier) || customNames[identifier] != nil
            || panelOrder.contains(identifier) || transientItems.contains(identifier)
    }

    /// Renames identifiers everywhere at once (so swaps like A→B, B→A work).
    func migrate(_ mapping: [ItemIdentifier: ItemIdentifier]) {
        guard !mapping.isEmpty else { return }
        func renamed(_ identifier: ItemIdentifier) -> ItemIdentifier { mapping[identifier] ?? identifier }
        isLoading = true
        hiddenFromPanel = Set(hiddenFromPanel.map(renamed))
        customNames = Dictionary(customNames.map { (renamed($0.key), $0.value) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<ItemIdentifier>()
        panelOrder = panelOrder.map(renamed).filter { seen.insert($0).inserted }
        knownItems = Set(knownItems.map(renamed))
        newItems = Set(newItems.map(renamed))
        transientItems = Set(transientItems.map(renamed))
        isLoading = false
        save()
    }

    // MARK: Persistence

    private func load() {
        isLoading = true
        defer { isLoading = false }
        guard let data = defaults.data(forKey: Self.storageKey),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data)
        else { return }
        hiddenFromPanel = Set(snapshot.hiddenFromPanel.map(ItemIdentifier.init(rawValue:)))
        customNames = Dictionary(uniqueKeysWithValues: snapshot.customNames.map { (ItemIdentifier(rawValue: $0.key), $0.value) })
        panelOrder = snapshot.panelOrder.map(ItemIdentifier.init(rawValue:))
        knownItems = Set(snapshot.knownItems.map(ItemIdentifier.init(rawValue:)))
        newItems = Set(snapshot.newItems.map(ItemIdentifier.init(rawValue:)))
        transientItems = Set(snapshot.transientItems.map(ItemIdentifier.init(rawValue:)))
    }

    private func save() {
        guard !isLoading else { return }
        let snapshot = Snapshot(
            hiddenFromPanel: hiddenFromPanel.map(\.rawValue).sorted(),
            customNames: Dictionary(uniqueKeysWithValues: customNames.map { ($0.key.rawValue, $0.value) }),
            panelOrder: panelOrder.map(\.rawValue),
            knownItems: knownItems.map(\.rawValue).sorted(),
            newItems: newItems.map(\.rawValue).sorted(),
            transientItems: transientItems.map(\.rawValue).sorted()
        )
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}
