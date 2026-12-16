//
//  LayoutSettingsView.swift
//  BarBarMan
//

import AppKit
import SwiftUI

struct LayoutSettingsView: View {
    let environment: AppEnvironment
    @State private var renaming: MenuBarItem?
    @State private var dropTarget: ItemSection?

    private var menuBar: MenuBarManager { environment.menuBar }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header

                MenuBarPreview(environment: environment)

                ForEach(ItemSection.allCases) { section in
                    SectionCard(
                        section: section,
                        items: items(in: section),
                        environment: environment,
                        isDropTarget: dropTarget == section,
                        onRename: { renaming = $0 }
                    )
                    .dropDestination(for: String.self) { identifiers, _ in
                        guard let raw = identifiers.first else { return false }
                        let identifier = ItemIdentifier(rawValue: raw)
                        guard let item = menuBar.item(for: identifier), menuBar.section(of: item) != section else { return false }
                        menuBar.setSection(section, for: identifier)
                        return true
                    } isTargeted: { targeted in
                        withAnimation(.easeOut(duration: 0.15)) {
                            if targeted { dropTarget = section } else if dropTarget == section { dropTarget = nil }
                        }
                    }
                }

                Label("Tip: to arrange items by hand, turn on “Show all items in the menu bar” in General, then hold ⌘ and drag items across the divider. Items left of the divider are tucked into the panel.", systemImage: "lightbulb")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(24)
        }
        .sheet(item: $renaming) { item in
            RenameSheet(item: item, preferences: environment.preferences)
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Decide where each item lives")
                    .font(.title3.weight(.semibold))
                Text("Drag items between sections. Changes apply to the menu bar right away.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                menuBar.requestRefresh()
                menuBar.captureImages(force: true)
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.glass)
        }
    }

    private func items(in section: ItemSection) -> [MenuBarItem] {
        switch section {
        case .menuBar: menuBar.menuBarItems
        case .panel: environment.preferences.sortedForPanel(menuBar.regularItems.filter { menuBar.section(of: $0) == .panel })
        case .hidden: menuBar.hiddenItems
        }
    }
}

// MARK: - Menu bar preview

/// A miniature of the right side of the menu bar, as it looks with BarBarMan.
private struct MenuBarPreview: View {
    let environment: AppEnvironment

    var body: some View {
        let menuBar = environment.menuBar
        let pinned = menuBar.menuBarItems
        let system = menuBar.systemItems.filter { ($0.windowTitle ?? "") != "AudioVideoModule" }

        VStack(alignment: .leading, spacing: 6) {
            Text("Menu bar preview")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Spacer(minLength: 0)
                ForEach(pinned) { item in
                    previewIcon(item)
                }
                Image(nsImage: GlyphRenderer.image(for: environment.settings.glyph, pointSize: 17))
                    .renderingMode(.template)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(.white.opacity(0.22), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .help("BarBarMan")
                ForEach(system) { item in
                    previewIcon(item)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 34)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .clipped()
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.16, green: 0.25, blue: 0.52), Color(red: 0.34, green: 0.22, blue: 0.56)],
                                         startPoint: .leading, endPoint: .trailing))
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .environment(\.colorScheme, .dark)
        }
    }

    private func previewIcon(_ item: MenuBarItem) -> some View {
        ItemIconView(item: item, entry: environment.images.entry(for: item.identifier), maxSize: CGSize(width: 120, height: 18))
            .foregroundStyle(.white)
            .help(environment.preferences.name(for: item))
    }
}

// MARK: - Section card

private struct SectionCard: View {
    let section: ItemSection
    let items: [MenuBarItem]
    let environment: AppEnvironment
    let isDropTarget: Bool
    let onRename: (MenuBarItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                SymbolBadge(symbol: section.symbol, color: section.color, size: 26)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(section.title).font(.headline)
                        Text("\(items.count)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.primary.opacity(0.07), in: Capsule())
                    }
                    Text(section.subtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            if items.isEmpty {
                Text("Drop items here")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    }
            } else {
                FlowLayout(spacing: 8) {
                    ForEach(items) { item in
                        ItemChip(item: item, section: section, environment: environment, onRename: onRename)
                    }
                }
            }
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: Theme.cardCornerRadius, style: .continuous)
                .fill(Color.primary.opacity(isDropTarget ? 0.07 : 0.035))
        }
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cardCornerRadius, style: .continuous)
                .strokeBorder(isDropTarget ? Color.accentColor : Color.primary.opacity(0.07), lineWidth: isDropTarget ? 2 : 1)
        }
    }
}

private struct ItemChip: View {
    let item: MenuBarItem
    let section: ItemSection
    let environment: AppEnvironment
    let onRename: (MenuBarItem) -> Void
    @State private var hovering = false

    var body: some View {
        let menuBar = environment.menuBar
        let busy = menuBar.isBusy(item)
        let name = environment.preferences.name(for: item)

        HStack(spacing: 7) {
            ItemIconView(item: item, entry: environment.images.entry(for: item.identifier), maxSize: CGSize(width: 60, height: 16))
                .frame(minWidth: 18)
            Text(name)
                .font(.callout)
                .lineLimit(1)
            if busy {
                ProgressView().controlSize(.mini)
            } else if environment.preferences.newItems.contains(item.identifier) {
                Circle().fill(Color.accentColor).frame(width: 6, height: 6)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(hovering ? 1 : 0.85))
                .shadow(color: .black.opacity(hovering ? 0.12 : 0.06), radius: hovering ? 4 : 1.5, y: 1)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08))
        }
        .opacity(busy ? 0.6 : 1)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .draggable(item.identifier.rawValue) {
            HStack(spacing: 6) {
                ItemIconView(item: item, entry: environment.images.entry(for: item.identifier), maxSize: CGSize(width: 60, height: 16))
                Text(name).font(.callout)
            }
            .padding(8)
        }
        .contextMenu {
            ForEach(ItemSection.allCases.filter { $0 != section }) { target in
                Button {
                    menuBar.setSection(target, for: item)
                } label: {
                    Label(target.moveTitle, systemImage: target.symbol)
                }
            }
            Divider()
            Button("Rename…") { onRename(item) }
            if environment.preferences.customNames[item.identifier] != nil {
                Button("Reset Name") { environment.preferences.setCustomName(nil, for: item.identifier) }
            }
            if section == .panel || section == .hidden {
                Divider()
                Button("Open") { menuBar.activate(item) }
            }
        }
        .help(item.source?.bundleID ?? name)
    }
}

private struct RenameSheet: View {
    let item: MenuBarItem
    let preferences: ItemPreferences
    @State private var name = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Rename Item").font(.headline)
            Text("Custom names are used in the panel and in search.")
                .font(.callout)
                .foregroundStyle(.secondary)
            TextField(item.displayName, text: $name)
                .textFieldStyle(.roundedBorder)
                .onSubmit(save)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 360)
        .onAppear { name = preferences.customNames[item.identifier] ?? "" }
    }

    private func save() {
        preferences.setCustomName(name, for: item.identifier)
        dismiss()
    }
}

extension ItemSection {
    var title: LocalizedStringKey {
        switch self {
        case .menuBar: "Menu Bar"
        case .panel: "Panel"
        case .hidden: "Hidden"
        }
    }

    var subtitle: LocalizedStringKey {
        switch self {
        case .menuBar: "Always visible in the menu bar."
        case .panel: "Tucked away — one click on BarBarMan’s icon brings them up."
        case .hidden: "Out of sight everywhere. Still running, still searchable in Layout."
        }
    }

    var moveTitle: LocalizedStringKey {
        switch self {
        case .menuBar: "Show in Menu Bar"
        case .panel: "Move to Panel"
        case .hidden: "Hide Completely"
        }
    }

    var symbol: String {
        switch self {
        case .menuBar: "menubar.rectangle"
        case .panel: "square.grid.2x2.fill"
        case .hidden: "eye.slash.fill"
        }
    }

    var color: Color {
        switch self {
        case .menuBar: .blue
        case .panel: .indigo
        case .hidden: .gray
        }
    }
}

// MARK: - Flow layout

/// Lays out children left to right, wrapping onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, maxWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
