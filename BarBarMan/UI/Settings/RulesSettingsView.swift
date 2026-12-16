//
//  RulesSettingsView.swift
//  BarBarMan
//

import AppKit
import SwiftUI

struct RulesSettingsView: View {
    let environment: AppEnvironment
    @State private var editing: SmartRule?

    private var store: RulesStore { environment.rulesStore }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 14) {
                    SymbolBadge(symbol: "wand.and.stars", color: .purple, size: 40)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Show the right items at the right time")
                            .font(.title3.weight(.semibold))
                        Text("Smart Rules bring items out of the panel while a condition holds, then tuck them away again.")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button {
                        editing = SmartRule(name: String(localized: "New Rule"))
                    } label: {
                        Label("New Rule", systemImage: "plus")
                    }
                    .buttonStyle(.glassProminent)
                }

                if store.rules.isEmpty {
                    templates
                } else {
                    VStack(spacing: 10) {
                        ForEach(store.rules) { rule in
                            RuleCard(rule: rule, environment: environment, onEdit: { editing = rule })
                        }
                    }
                    templates
                }
            }
            .padding(24)
        }
        .sheet(item: $editing) { rule in
            RuleEditorView(environment: environment, rule: rule) { saved in
                store.upsert(saved)
            }
        }
    }

    private var templates: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(store.rules.isEmpty ? "Start from an idea" : "More ideas")
                .font(.headline)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(RuleTemplate.all) { template in
                    TemplateCard(template: template) {
                        editing = template.makeRule(items: environment.menuBar.regularItems)
                    }
                }
            }
        }
    }
}

// MARK: - Rule card

private struct RuleCard: View {
    let rule: SmartRule
    let environment: AppEnvironment
    let onEdit: () -> Void
    @State private var hovering = false

    var body: some View {
        let active = environment.ruleEngine.isActive(rule)
        let store = environment.rulesStore

        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(rule.name.isEmpty ? String(localized: "Untitled Rule") : rule.name)
                        .font(.headline)
                    if active {
                        HStack(spacing: 4) {
                            Circle().fill(.green).frame(width: 6, height: 6)
                            Text("Active")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(.green.opacity(0.12), in: Capsule())
                    }
                }
                Text(RuleDescriber.conditionsSummary(rule))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Image(systemName: "arrow.turn.down.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    TargetStrip(targets: rule.targets, environment: environment)
                }
            }
            Spacer()
            if hovering {
                Button(action: onEdit) { Image(systemName: "pencil") }
                    .buttonStyle(.borderless)
                    .help("Edit")
                Button { store.delete(rule) } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .help("Delete")
            }
            Toggle("", isOn: Binding(
                get: { rule.isEnabled },
                set: { enabled in
                    var updated = rule
                    updated.isEnabled = enabled
                    store.upsert(updated)
                }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: Theme.cardCornerRadius, style: .continuous)
                .fill(Color.primary.opacity(hovering ? 0.055 : 0.035))
        }
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cardCornerRadius, style: .continuous)
                .strokeBorder(active ? Color.green.opacity(0.35) : Color.primary.opacity(0.07))
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2, perform: onEdit)
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// Small icons of a rule's target items.
struct TargetStrip: View {
    let targets: [ItemIdentifier]
    let environment: AppEnvironment

    var body: some View {
        HStack(spacing: 6) {
            ForEach(targets.prefix(8), id: \.self) { identifier in
                if let item = environment.menuBar.item(for: identifier) {
                    ItemIconView(item: item, entry: environment.images.entry(for: identifier), maxSize: CGSize(width: 50, height: 14))
                        .help(environment.preferences.name(for: item))
                } else {
                    Text(RuleDescriber.fallbackName(for: identifier))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if targets.count > 8 {
                Text("+\(targets.count - 8)").font(.caption).foregroundStyle(.secondary)
            }
            if targets.isEmpty {
                Text("No items selected").font(.caption).foregroundStyle(.orange)
            }
        }
    }
}

// MARK: - Templates

struct RuleTemplate: Identifiable {
    let id: String
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let symbol: String
    let color: Color
    let make: ([MenuBarItem]) -> SmartRule

    func makeRule(items: [MenuBarItem]) -> SmartRule { make(items) }

    static let all: [RuleTemplate] = [
        RuleTemplate(
            id: "battery", title: "Low battery", detail: "Show the battery item below 20%.",
            symbol: "battery.25percent", color: .green
        ) { items in
            SmartRule(
                name: String(localized: "Low battery"),
                targets: items.filter { ($0.windowTitle ?? "").localizedCaseInsensitiveContains("battery") }.map(\.identifier),
                conditions: [RuleCondition(.batteryBelow(percent: 20))]
            )
        },
        RuleTemplate(
            id: "wifi", title: "On a specific Wi‑Fi", detail: "e.g. show your VPN at the office.",
            symbol: "wifi", color: .blue
        ) { _ in
            SmartRule(name: String(localized: "At the office"), conditions: [RuleCondition(.wifiNetwork(ssid: ""))])
        },
        RuleTemplate(
            id: "display", title: "External display", detail: "More room? Show more items.",
            symbol: "display.2", color: .orange
        ) { _ in
            SmartRule(name: String(localized: "Docked"), conditions: [RuleCondition(.externalDisplay(connected: true))])
        },
        RuleTemplate(
            id: "work", title: "Working hours", detail: "Weekdays 9:00–18:00.",
            symbol: "briefcase.fill", color: .indigo
        ) { _ in
            SmartRule(name: String(localized: "Working hours"), conditions: [RuleCondition.Category.time.defaultCondition])
        },
    ]
}

private struct TemplateCard: View {
    let template: RuleTemplate
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                SymbolBadge(symbol: template.symbol, color: template.color, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(template.title).font(.callout.weight(.semibold))
                    Text(template.detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "plus.circle.fill")
                    .foregroundStyle(hovering ? Color.accentColor : Color.secondary.opacity(0.5))
            }
            .padding(12)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.primary.opacity(hovering ? 0.06 : 0.03))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

// MARK: - Describing rules

nonisolated enum RuleDescriber {
    static func conditionsSummary(_ rule: SmartRule) -> String {
        guard !rule.conditions.isEmpty else { return String(localized: "No conditions yet") }
        let parts = rule.conditions.map(describe)
        let joiner = rule.matchAll ? String(localized: " and ") : String(localized: " or ")
        return String(localized: "When \(parts.joined(separator: joiner))")
    }

    static func describe(_ condition: RuleCondition) -> String {
        switch condition.kind {
        case .batteryBelow(let percent):
            return String(localized: "battery is below \(percent)%")
        case .power(let power):
            switch power {
            case .battery: return String(localized: "running on battery")
            case .adapter: return String(localized: "connected to power")
            case .charging: return String(localized: "charging")
            }
        case .wifiNetwork(let ssid):
            return ssid.isEmpty ? String(localized: "on a Wi‑Fi network (not set)") : String(localized: "on Wi‑Fi “\(ssid)”")
        case .appRunning(_, let name):
            return name.isEmpty ? String(localized: "an app (not set) is running") : String(localized: "\(name) is running")
        case .appFrontmost(_, let name):
            return name.isEmpty ? String(localized: "an app (not set) is in front") : String(localized: "\(name) is in front")
        case .externalDisplay(let connected):
            return connected ? String(localized: "an external display is connected") : String(localized: "no external display is connected")
        case .timeRange(let start, let end, _):
            return String(localized: "it’s between \(clock(start)) and \(clock(end))")
        }
    }

    static func clock(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    static func fallbackName(for identifier: ItemIdentifier) -> String {
        let namespace = identifier.namespace
        return namespace.components(separatedBy: ".").last ?? namespace
    }
}
