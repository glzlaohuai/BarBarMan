//
//  RuleEditorView.swift
//  BarBarMan
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct RuleEditorView: View {
    let environment: AppEnvironment
    let onSave: (SmartRule) -> Void
    @State private var rule: SmartRule
    @Environment(\.dismiss) private var dismiss

    init(environment: AppEnvironment, rule: SmartRule, onSave: @escaping (SmartRule) -> Void) {
        self.environment = environment
        self.onSave = onSave
        _rule = State(initialValue: rule)
    }

    private var canSave: Bool {
        !rule.targets.isEmpty && !rule.conditions.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                SymbolBadge(symbol: "wand.and.stars", color: .purple, size: 30)
                TextField("Rule name", text: $rule.name)
                    .textFieldStyle(.plain)
                    .font(.title3.weight(.semibold))
            }
            .padding(20)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    conditionsSection
                    targetsSection
                }
                .padding(20)
            }

            Divider()

            HStack {
                if !canSave {
                    Text("Choose at least one condition and one item.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save Rule") {
                    onSave(rule)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(!canSave)
            }
            .padding(16)
        }
        .frame(width: 600, height: 620)
    }

    // MARK: Conditions

    private var conditionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("When").font(.headline)
                Picker("", selection: $rule.matchAll) {
                    Text("all conditions match").tag(true)
                    Text("any condition matches").tag(false)
                }
                .labelsHidden()
                .fixedSize()
                Spacer()
                Menu {
                    ForEach(RuleCondition.Category.allCases) { category in
                        Button {
                            withAnimation(Theme.springSoft) { rule.conditions.append(category.defaultCondition) }
                        } label: {
                            Label(category.title, systemImage: category.symbol)
                        }
                    }
                } label: {
                    Label("Add Condition", systemImage: "plus")
                }
                .fixedSize()
            }

            if rule.conditions.isEmpty {
                Text("Add a condition, such as low battery or a Wi‑Fi network.")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    }
            } else {
                VStack(spacing: 8) {
                    ForEach($rule.conditions) { $condition in
                        ConditionRow(condition: $condition, environment: environment) {
                            withAnimation(Theme.springSoft) {
                                rule.conditions.removeAll { $0.id == condition.id }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Targets

    private var targetsSection: some View {
        let items = environment.menuBar.regularItems
        let missing = rule.targets.filter { identifier in !items.contains { $0.identifier == identifier } }

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Show these items in the menu bar").font(.headline)
                Spacer()
                Text("\(rule.targets.count) selected")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            FlowLayout(spacing: 8) {
                ForEach(items) { item in
                    let selected = rule.targets.contains(item.identifier)
                    Button {
                        withAnimation(Theme.springSnappy) {
                            if selected {
                                rule.targets.removeAll { $0 == item.identifier }
                            } else {
                                rule.targets.append(item.identifier)
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            ItemIconView(item: item, entry: environment.images.entry(for: item.identifier), maxSize: CGSize(width: 50, height: 15))
                            Text(environment.preferences.name(for: item)).font(.callout).lineLimit(1)
                            if selected {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.white)
                            }
                        }
                        .foregroundStyle(selected ? Color.white : Color.primary)
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                        .background {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(selected ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(Color.primary.opacity(0.06)))
                        }
                    }
                    .buttonStyle(.plain)
                }
                ForEach(missing, id: \.self) { identifier in
                    HStack(spacing: 6) {
                        Image(systemName: "moon.zzz")
                        Text(RuleDescriber.fallbackName(for: identifier)).lineLimit(1)
                        Button {
                            rule.targets.removeAll { $0 == identifier }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .buttonStyle(.plain)
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .help("This app isn’t running right now")
                }
            }
        }
    }
}

// MARK: - Condition row

private struct ConditionRow: View {
    @Binding var condition: RuleCondition
    let environment: AppEnvironment
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            SymbolBadge(symbol: condition.category.symbol, color: .purple.opacity(0.85), size: 26)
            editor
            Spacer(minLength: 0)
            Button(action: onDelete) {
                Image(systemName: "minus.circle.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Remove Condition")
        }
        .padding(12)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder
    private var editor: some View {
        switch condition.kind {
        case .batteryBelow(let percent):
            HStack(spacing: 10) {
                Text("Battery below")
                Slider(value: Binding(
                    get: { Double(percent) },
                    set: { condition.kind = .batteryBelow(percent: Int($0)) }
                ), in: 5 ... 95, step: 5)
                .frame(width: 180)
                Text("\(percent)%").monospacedDigit().frame(width: 40, alignment: .leading)
            }

        case .power(let power):
            Picker("Power", selection: Binding(get: { power }, set: { condition.kind = .power($0) })) {
                Text("On battery").tag(PowerState.battery)
                Text("Connected to power").tag(PowerState.adapter)
                Text("Charging").tag(PowerState.charging)
            }
            .fixedSize()

        case .wifiNetwork(let ssid):
            WiFiEditor(ssid: ssid, state: environment.systemState) { condition.kind = .wifiNetwork(ssid: $0) }

        case .appRunning(let bundleID, let name):
            HStack(spacing: 8) {
                AppPicker(bundleID: bundleID, name: name) { condition.kind = .appRunning(bundleID: $0, name: $1) }
                Text("is running").foregroundStyle(.secondary)
            }

        case .appFrontmost(let bundleID, let name):
            HStack(spacing: 8) {
                AppPicker(bundleID: bundleID, name: name) { condition.kind = .appFrontmost(bundleID: $0, name: $1) }
                Text("is in front").foregroundStyle(.secondary)
            }

        case .externalDisplay(let connected):
            Picker("External display", selection: Binding(get: { connected }, set: { condition.kind = .externalDisplay(connected: $0) })) {
                Text("Connected").tag(true)
                Text("Not connected").tag(false)
            }
            .fixedSize()

        case .timeRange(let start, let end, let weekdays):
            TimeRangeEditor(start: start, end: end, weekdays: weekdays) { condition.kind = .timeRange(start: $0, end: $1, weekdays: $2) }
        }
    }
}

private struct WiFiEditor: View {
    let ssid: String
    let state: SystemState
    let onChange: (String) -> Void
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Wi‑Fi is")
                TextField("Network name", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 170)
                    .onChange(of: text) { onChange(text) }
                Button("Use Current") {
                    if state.canReadWiFiName {
                        state.readWiFi()
                        if let current = state.wifiSSID { text = current }
                    } else {
                        state.requestLocationAccess()
                    }
                }
                .controlSize(.small)
            }
            if !state.canReadWiFiName {
                Label("macOS requires Location Services to read Wi‑Fi names.", systemImage: "location.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .onAppear { text = ssid }
    }
}

private struct AppPicker: View {
    let bundleID: String
    let name: String
    let onChange: (String, String) -> Void

    var body: some View {
        Menu {
            let apps = NSWorkspace.shared.runningApplications
                .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil }
                .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
            Section("Running Apps") {
                ForEach(apps, id: \.processIdentifier) { app in
                    Button {
                        onChange(app.bundleIdentifier ?? "", app.localizedName ?? "")
                    } label: {
                        if let icon = app.icon {
                            Image(nsImage: resized(icon))
                        }
                        Text(app.localizedName ?? app.bundleIdentifier ?? "")
                    }
                }
            }
            Divider()
            Button("Choose Another App…") { chooseApp() }
        } label: {
            HStack(spacing: 6) {
                if !bundleID.isEmpty, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                    Image(nsImage: resized(NSWorkspace.shared.icon(forFile: url.path)))
                }
                Text(name.isEmpty ? String(localized: "Choose App") : name)
            }
        }
        .fixedSize()
    }

    private func resized(_ image: NSImage) -> NSImage {
        let copy = image.copy() as? NSImage ?? image
        copy.size = NSSize(width: 16, height: 16)
        return copy
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url, let bundle = Bundle(url: url), let identifier = bundle.bundleIdentifier else { return }
        let displayName = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        onChange(identifier, displayName)
    }
}

private struct TimeRangeEditor: View {
    let start: Int
    let end: Int
    let weekdays: Set<Int>
    let onChange: (Int, Int, Set<Int>) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Between")
                DatePicker("", selection: binding(for: start) { onChange($0, end, weekdays) }, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                Text("and")
                DatePicker("", selection: binding(for: end) { onChange(start, $0, weekdays) }, displayedComponents: .hourAndMinute)
                    .labelsHidden()
            }
            HStack(spacing: 4) {
                let symbols = Calendar.current.veryShortWeekdaySymbols
                ForEach(weekdayOrder, id: \.self) { day in
                    let on = weekdays.contains(day)
                    Button {
                        var updated = weekdays
                        if on { updated.remove(day) } else { updated.insert(day) }
                        onChange(start, end, updated)
                    } label: {
                        Text(symbols[day - 1])
                            .font(.caption.weight(.semibold))
                            .frame(width: 24, height: 24)
                            .foregroundStyle(on ? Color.white : Color.primary)
                            .background(on ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(Color.primary.opacity(0.07)), in: Circle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var weekdayOrder: [Int] {
        let first = Calendar.current.firstWeekday
        return (0 ..< 7).map { (first - 1 + $0) % 7 + 1 }
    }

    private func binding(for minutes: Int, set: @escaping (Int) -> Void) -> Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
        } set: { date in
            let components = Calendar.current.dateComponents([.hour, .minute], from: date)
            set((components.hour ?? 0) * 60 + (components.minute ?? 0))
        }
    }
}

extension RuleCondition.Category {
    var title: LocalizedStringKey {
        switch self {
        case .battery: "Battery Level"
        case .power: "Power Source"
        case .wifi: "Wi‑Fi Network"
        case .appRunning: "App Is Running"
        case .appFrontmost: "App Is in Front"
        case .display: "External Display"
        case .time: "Time of Day"
        }
    }
}
