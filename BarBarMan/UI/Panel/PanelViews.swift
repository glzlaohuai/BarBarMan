//
//  PanelViews.swift
//  BarBarMan
//

import AppKit
import SwiftUI

// MARK: - Root

struct PanelRootView: View {
    @Bindable var model: PanelModel

    var body: some View {
        Group {
            switch model.style {
            case .grid: GridPanelView(model: model)
            case .list: ListPanelView(model: model)
            case .bar: BarPanelView(model: model)
            }
        }
        .shadow(color: .black.opacity(0.22), radius: 18, y: 10)
        .scaleEffect(model.isPresented ? 1 : 0.965, anchor: .top)
        .opacity(model.isPresented ? 1 : 0)
        .offset(y: model.isPresented ? 0 : -4)
        .fixedSize()
        // Transparent margin so the shadow fades out instead of being clipped by the window.
        .padding(PanelRootView.shadowMargin)
    }

    static let shadowMargin: CGFloat = 28
}

// MARK: - Grid

private enum GridMetrics {
    static let tileWidth: CGFloat = 74
    static let spacing: CGFloat = 4
    static let inset: CGFloat = 10
    static let maxRows = 5

    static func tileHeight(labels: Bool) -> CGFloat { labels ? 66 : 48 }

    static func columns(for count: Int) -> Int { min(max(count, 4), 6) }

    static func width(columns: Int) -> CGFloat {
        CGFloat(columns) * tileWidth + CGFloat(columns - 1) * spacing + inset * 2
    }
}

struct GridPanelView: View {
    @Bindable var model: PanelModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        let columns = GridMetrics.columns(for: model.allItems.count)
        let width = GridMetrics.width(columns: columns)
        let items = model.visibleItems
        let tileHeight = GridMetrics.tileHeight(labels: model.settings.showLabels || model.isEditing)
        let rows = Int(ceil(Double(items.count) / Double(columns)))
        let visibleRows = min(rows, GridMetrics.maxRows)
        let gridHeight = CGFloat(visibleRows) * tileHeight + CGFloat(max(visibleRows - 1, 0)) * GridMetrics.spacing

        VStack(spacing: 0) {
            PanelSearchField(model: model, focus: $searchFocused, columns: columns)
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, 8)

            PanelBannerView(model: model)
                .padding(.horizontal, 12)

            if items.isEmpty {
                PanelEmptyState(model: model)
                    .frame(height: 150)
            } else {
                ScrollView {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.fixed(GridMetrics.tileWidth), spacing: GridMetrics.spacing), count: columns),
                        spacing: GridMetrics.spacing
                    ) {
                        ForEach(items) { item in
                            GridTile(item: item, model: model, width: GridMetrics.tileWidth, height: tileHeight)
                        }
                    }
                    .padding(.horizontal, GridMetrics.inset)
                }
                .scrollIndicators(.never)
                .scrollDisabled(rows <= GridMetrics.maxRows)
                .frame(height: gridHeight)
            }

            PanelFooter(model: model)
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, 10)
        }
        .frame(width: width)
        .glassEffect(.regular, in: .rect(cornerRadius: Theme.panelCornerRadius))
        .onAppear { searchFocused = true }
        .onChange(of: model.presentationID) { searchFocused = true }
    }
}

private struct GridTile: View {
    let item: MenuBarItem
    @Bindable var model: PanelModel
    let width: CGFloat
    let height: CGFloat

    @State private var hovering = false
    @State private var pressed = false

    var body: some View {
        let selected = model.selection == item.identifier && !model.isEditing
        let name = model.name(for: item)

        VStack(spacing: 6) {
            ItemIconView(
                item: item,
                entry: model.images.entry(for: item.identifier),
                useAppIcon: model.useAppIcons,
                maxSize: CGSize(width: width - 14, height: 22)
            )
            .frame(height: 24)

            if model.isEditing {
                TileEditControls(item: item, model: model)
            } else if model.settings.showLabels {
                Text(name)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(selected ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: width - 10)
            }
        }
        .frame(width: width, height: height)
        .background {
            RoundedRectangle(cornerRadius: Theme.tileCornerRadius, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(hovering ? 0.075 : 0))
        }
        .overlay {
            if model.isEditing {
                RoundedRectangle(cornerRadius: Theme.tileCornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
        }
        .overlay(alignment: .topTrailing) {
            if model.isNew(item) { NewDot().padding(7) }
        }
        .overlay(alignment: .topLeading) {
            if model.isOverflowing(item) {
                Image(systemName: "pin.fill")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(.tertiary)
                    .padding(8)
                    .help("Pinned to the menu bar, but there isn’t room to show it")
            }
        }
        .overlay {
            if model.isBusy(item) {
                ProgressView().controlSize(.small)
            }
        }
        .scaleEffect(pressed ? 0.93 : 1)
        .animation(Theme.springSnappy, value: pressed)
        .animation(.easeOut(duration: 0.12), value: hovering)
        .animation(.easeOut(duration: 0.12), value: selected)
        .overlay {
            if !model.isEditing {
                ClickCatcher(
                    onHover: { inside in
                        hovering = inside
                        if inside { model.selection = item.identifier }
                    },
                    onPress: { pressed = $0 },
                    onClick: { button, modifiers in model.activate(item, button: button, modifiers: modifiers) }
                )
            }
        }
        .onHover { if model.isEditing { hovering = $0 } }
        .help(name)
        .draggable(item.identifier.rawValue) {
            ItemIconView(item: item, entry: model.images.entry(for: item.identifier), useAppIcon: model.useAppIcons)
                .padding(8)
        }
        .dropDestination(for: String.self) { identifiers, _ in
            guard model.isEditing, let raw = identifiers.first else { return false }
            withAnimation(Theme.springSoft) {
                model.move(ItemIdentifier(rawValue: raw), before: item.identifier)
            }
            return true
        }
    }
}

private struct TileEditControls: View {
    let item: MenuBarItem
    @Bindable var model: PanelModel

    var body: some View {
        HStack(spacing: 4) {
            MiniButton(symbol: "menubar.arrow.up.rectangle", help: "Show in Menu Bar") { model.pin(item) }
            MiniButton(symbol: "eye.slash", help: "Hide Completely") { model.hide(item) }
        }
    }
}

private struct MiniButton: View {
    let symbol: String
    let help: LocalizedStringKey
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .semibold))
                .frame(width: 24, height: 18)
                .foregroundStyle(hovering ? Color.accentColor : Color.secondary)
                .background(Color.primary.opacity(hovering ? 0.12 : 0.07), in: Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

private struct NewDot: View {
    var body: some View {
        Circle()
            .fill(Color.accentColor)
            .frame(width: 7, height: 7)
            .shadow(color: Color.accentColor.opacity(0.6), radius: 3)
            .help("New")
    }
}

// MARK: - List

struct ListPanelView: View {
    @Bindable var model: PanelModel
    @FocusState private var searchFocused: Bool

    private let rowHeight: CGFloat = 40
    private let maxRows = 9

    var body: some View {
        let items = model.visibleItems
        let height = CGFloat(min(items.count, maxRows)) * (rowHeight + 2)

        VStack(spacing: 0) {
            PanelSearchField(model: model, focus: $searchFocused, columns: 1)
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, 8)

            PanelBannerView(model: model)
                .padding(.horizontal, 12)

            if items.isEmpty {
                PanelEmptyState(model: model)
                    .frame(height: 150)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(items) { item in
                            ListRow(item: item, model: model, height: rowHeight)
                        }
                    }
                    .padding(.horizontal, 8)
                }
                .scrollIndicators(.never)
                .scrollDisabled(items.count <= maxRows)
                .frame(height: height)
            }

            PanelFooter(model: model)
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, 10)
        }
        .frame(width: 320)
        .glassEffect(.regular, in: .rect(cornerRadius: Theme.panelCornerRadius))
        .onAppear { searchFocused = true }
        .onChange(of: model.presentationID) { searchFocused = true }
    }
}

private struct ListRow: View {
    let item: MenuBarItem
    @Bindable var model: PanelModel
    let height: CGFloat

    @State private var hovering = false
    @State private var pressed = false

    var body: some View {
        let selected = model.selection == item.identifier && !model.isEditing
        let name = model.name(for: item)
        let subtitle = subtitle(name: name)

        HStack(spacing: 10) {
            ItemIconView(
                item: item,
                entry: model.images.entry(for: item.identifier),
                useAppIcon: model.useAppIcons,
                maxSize: CGSize(width: 44, height: 20)
            )
            .frame(width: 46, height: 26)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 6)

            if model.isEditing {
                TileEditControls(item: item, model: model)
            } else if model.isBusy(item) {
                ProgressView().controlSize(.small)
            } else if model.isNew(item) {
                Text("New")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor, in: Capsule())
            } else if model.isOverflowing(item) {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: height)
        .background {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(hovering ? 0.07 : 0))
        }
        .scaleEffect(pressed ? 0.98 : 1)
        .animation(Theme.springSnappy, value: pressed)
        .animation(.easeOut(duration: 0.12), value: selected)
        .overlay {
            if !model.isEditing {
                ClickCatcher(
                    onHover: { inside in
                        hovering = inside
                        if inside { model.selection = item.identifier }
                    },
                    onPress: { pressed = $0 },
                    onClick: { button, modifiers in model.activate(item, button: button, modifiers: modifiers) }
                )
            }
        }
        .onHover { if model.isEditing { hovering = $0 } }
        .draggable(item.identifier.rawValue)
        .dropDestination(for: String.self) { identifiers, _ in
            guard model.isEditing, let raw = identifiers.first else { return false }
            withAnimation(Theme.springSoft) {
                model.move(ItemIdentifier(rawValue: raw), before: item.identifier)
            }
            return true
        }
    }

    private func subtitle(name: String) -> String? {
        if let appName = item.source?.name, appName != name { return appName }
        if let title = item.axTitle, title != name { return title }
        return nil
    }
}

// MARK: - Bar

struct BarPanelView: View {
    @Bindable var model: PanelModel

    var body: some View {
        let items = model.visibleItems
        HStack(spacing: 2) {
            if items.isEmpty {
                Text("Nothing tucked away")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 2) {
                        ForEach(items) { item in
                            BarTile(item: item, model: model)
                        }
                    }
                }
                .scrollIndicators(.never)
                .frame(maxWidth: (NSScreen.main?.frame.width ?? 1400) - 120)
                .fixedSize(horizontal: items.count < 30, vertical: false)
            }

            Rectangle()
                .fill(Color.primary.opacity(0.12))
                .frame(width: 1, height: 16)
                .padding(.horizontal, 4)

            HoverIconButton(symbol: "gearshape", help: "Settings") { model.openSettings() }
        }
        .padding(.horizontal, 6)
        .frame(height: 38)
        .glassEffect(.regular, in: .rect(cornerRadius: 14))
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { model.moveSelection(by: -1); return .handled }
        .onKeyPress(.rightArrow) { model.moveSelection(by: 1); return .handled }
        .onKeyPress(.return) { model.activateSelection(); return .handled }
    }
}

private struct BarTile: View {
    let item: MenuBarItem
    @Bindable var model: PanelModel
    @State private var hovering = false
    @State private var pressed = false

    var body: some View {
        let selected = model.selection == item.identifier
        ItemIconView(
            item: item,
            entry: model.images.entry(for: item.identifier),
            useAppIcon: model.useAppIcons,
            maxSize: CGSize(width: 90, height: 20)
        )
        .padding(.horizontal, 8)
        .frame(minWidth: 32, minHeight: 30)
        .background {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.2) : Color.primary.opacity(hovering ? 0.08 : 0))
        }
        .overlay(alignment: .topTrailing) {
            if model.isNew(item) { NewDot().scaleEffect(0.8).padding(3) }
        }
        .scaleEffect(pressed ? 0.92 : 1)
        .animation(Theme.springSnappy, value: pressed)
        .overlay {
            ClickCatcher(
                onHover: { inside in
                    hovering = inside
                    if inside { model.selection = item.identifier }
                },
                onPress: { pressed = $0 },
                onClick: { button, modifiers in model.activate(item, button: button, modifiers: modifiers) }
            )
        }
        .help(model.name(for: item))
    }
}

// MARK: - Shared pieces

private struct PanelSearchField: View {
    @Bindable var model: PanelModel
    var focus: FocusState<Bool>.Binding
    let columns: Int

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.secondary)
            TextField("Search menu bar items", text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused(focus)
                .focusEffectDisabled()
                .onKeyPress(.downArrow) { model.moveSelection(by: columns); return .handled }
                .onKeyPress(.upArrow) { model.moveSelection(by: -columns); return .handled }
                .onKeyPress(.tab) { model.moveSelection(by: 1); return .handled }
                .onKeyPress(.leftArrow) {
                    guard model.query.isEmpty else { return .ignored }
                    model.moveSelection(by: -1)
                    return .handled
                }
                .onKeyPress(.rightArrow) {
                    guard model.query.isEmpty else { return .ignored }
                    model.moveSelection(by: 1)
                    return .handled
                }
                .onKeyPress(.return) {
                    model.activateSelection()
                    return .handled
                }
                .onExitCommand { model.onClose?() }
            if !model.query.isEmpty {
                Button {
                    model.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .transition(.opacity.combined(with: .scale(scale: 0.6)))
            }
        }
        .padding(.horizontal, 11)
        .frame(height: 32)
        .background(Color.primary.opacity(0.065), in: Capsule())
        .animation(.easeOut(duration: 0.12), value: model.query.isEmpty)
    }
}

private struct PanelFooter: View {
    @Bindable var model: PanelModel

    var body: some View {
        HStack(spacing: 4) {
            Group {
                if model.isEditing {
                    Text("Drag to reorder")
                } else {
                    Text("\(model.allItems.count) items")
                }
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .contentTransition(.numericText())

            Spacer()

            HoverIconButton(
                symbol: model.isEditing ? "checkmark" : "square.grid.2x2",
                help: model.isEditing ? "Done" : "Arrange",
                isActive: model.isEditing
            ) {
                withAnimation(Theme.springSoft) { model.isEditing.toggle() }
            }
            HoverIconButton(symbol: "gearshape", help: "Settings") {
                model.openSettings()
            }
        }
    }
}

private struct PanelBannerView: View {
    @Bindable var model: PanelModel

    var body: some View {
        Group {
            if !model.permissions.accessibility {
                banner(
                    symbol: "hand.raised.fill", tint: .orange,
                    text: "Allow Accessibility so BarBarMan can open items.",
                    action: "Allow"
                ) { model.requestPermission(.accessibility) }
            } else if !model.menuBar.overflowingItems.isEmpty {
                banner(
                    symbol: "rectangle.topthird.inset.filled", tint: .blue,
                    text: "Some pinned items don’t fit in the menu bar.",
                    action: "Tuck Away"
                ) { model.moveOverflowIntoPanel() }
            } else if model.settings.iconMode == .live, !model.permissions.screenRecording, !model.permissions.screenRecordingNeedsRelaunch {
                banner(
                    symbol: "photo.fill", tint: .purple,
                    text: "Allow Screen Recording to see live icons.",
                    action: "Allow"
                ) { model.requestPermission(.screenRecording) }
            }
        }
        .padding(.bottom, 8)
    }

    private func banner(symbol: String, tint: Color, text: LocalizedStringKey, action: LocalizedStringKey, perform: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(.primary.opacity(0.85))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(action: perform) {
                Text(action)
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.glassProminent)
            .tint(tint)
            .controlSize(.small)
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct PanelEmptyState: View {
    @Bindable var model: PanelModel

    var body: some View {
        VStack(spacing: 8) {
            if model.query.isEmpty {
                Image(systemName: "sparkles")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(.tint)
                    .symbolEffect(.pulse, options: .nonRepeating)
                Text("All tidy")
                    .font(.system(size: 14, weight: .semibold))
                Text("New menu bar items will be collected here.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(.secondary)
                Text("No Results for “\(model.query)”")
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
    }
}
