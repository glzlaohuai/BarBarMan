//
//  Components.swift
//  BarBarMan
//

import AppKit
import SwiftUI

// MARK: - Theme

enum Theme {
    static let panelCornerRadius: CGFloat = 26
    static let tileCornerRadius: CGFloat = 14
    static let cardCornerRadius: CGFloat = 16

    static let springSnappy = Animation.spring(response: 0.26, dampingFraction: 0.82)
    static let springSoft = Animation.spring(response: 0.36, dampingFraction: 0.88)
}

// MARK: - App icons

/// Caches app icons looked up by bundle URL.
@MainActor
final class AppIconCache {
    static let shared = AppIconCache()
    private var icons: [URL: NSImage] = [:]

    func icon(for url: URL?) -> NSImage? {
        guard let url else { return nil }
        if let cached = icons[url] { return cached }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: 64, height: 64)
        icons[url] = icon
        return icon
    }
}

// MARK: - Item icon

/// Draws a menu bar item: its live snapshot when available, otherwise its app's icon.
struct ItemIconView: View {
    let item: MenuBarItem
    let entry: ItemImageCache.Entry?
    var useAppIcon = false
    var maxSize = CGSize(width: 58, height: 22)

    var body: some View {
        if !useAppIcon, let entry {
            let size = fitted(entry.size)
            Image(nsImage: entry.image)
                .renderingMode(entry.isTemplate ? .template : .original)
                .resizable()
                .interpolation(.high)
                .frame(width: size.width, height: size.height)
                .foregroundStyle(.primary)
        } else if let icon = AppIconCache.shared.icon(for: item.source?.bundleURL) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: maxSize.height + 4, height: maxSize.height + 4)
        } else {
            Image(systemName: "app.dashed")
                .font(.system(size: maxSize.height * 0.8, weight: .regular))
                .foregroundStyle(.secondary)
        }
    }

    private func fitted(_ size: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0 else { return maxSize }
        let scale = min(1, maxSize.width / size.width, maxSize.height / size.height)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }
}

// MARK: - Click catcher

/// An AppKit overlay that reports left/right clicks with modifiers, press state and hover —
/// things SwiftUI gestures can't express precisely (right-click without a context menu).
struct ClickCatcher: NSViewRepresentable {
    var onHover: (Bool) -> Void = { _ in }
    var onPress: (Bool) -> Void = { _ in }
    var onClick: (ClickButton, NSEvent.ModifierFlags) -> Void

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.configure(self)
        return view
    }

    func updateNSView(_ view: CatcherView, context: Context) {
        view.configure(self)
    }

    final class CatcherView: NSView {
        private var onHover: (Bool) -> Void = { _ in }
        private var onPress: (Bool) -> Void = { _ in }
        private var onClick: (ClickButton, NSEvent.ModifierFlags) -> Void = { _, _ in }
        private var trackingArea: NSTrackingArea?

        func configure(_ catcher: ClickCatcher) {
            onHover = catcher.onHover
            onPress = catcher.onPress
            onClick = catcher.onClick
        }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let trackingArea { removeTrackingArea(trackingArea) }
            let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
            addTrackingArea(area)
            trackingArea = area
        }

        override func mouseEntered(with event: NSEvent) { onHover(true) }
        override func mouseExited(with event: NSEvent) { onHover(false) }

        override func mouseDown(with event: NSEvent) { onPress(true) }
        override func mouseUp(with event: NSEvent) {
            onPress(false)
            if isInside(event) { onClick(.left, event.modifierFlags.intersection(.deviceIndependentFlagsMask)) }
        }

        override func rightMouseDown(with event: NSEvent) { onPress(true) }
        override func rightMouseUp(with event: NSEvent) {
            onPress(false)
            if isInside(event) { onClick(.right, event.modifierFlags.intersection(.deviceIndependentFlagsMask)) }
        }

        private func isInside(_ event: NSEvent) -> Bool {
            bounds.contains(convert(event.locationInWindow, from: nil))
        }
    }
}

// MARK: - Search

/// Fuzzy-ish matching that also understands pinyin, so "wx" finds 微信 and "feishu" finds 飞书.
enum SearchIndex {
    static func matches(_ query: String, in fields: [String]) -> Bool {
        let needle = normalize(query)
        guard !needle.isEmpty else { return true }
        return fields.contains { field in
            keys(for: field).contains { $0.contains(needle) }
        }
    }

    private static func normalize(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: " ", with: "")
    }

    private static func keys(for text: String) -> [String] {
        let lower = text.lowercased()
        var keys = [lower.replacingOccurrences(of: " ", with: "")]
        if let latin = text.applyingTransform(.toLatin, reverse: false)?
            .applyingTransform(.stripDiacritics, reverse: false)?.lowercased(), latin != lower {
            keys.append(latin.replacingOccurrences(of: " ", with: ""))
            keys.append(latin.split(separator: " ").compactMap(\.first).map(String.init).joined())
        }
        return keys
    }
}

// MARK: - Small building blocks

/// A rounded, colourful SF Symbol badge in the style of System Settings.
struct SymbolBadge: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 22

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(color.gradient)
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.52, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .shadow(color: color.opacity(0.25), radius: 1.5, y: 0.5)
    }
}

/// A pill showing whether a permission is granted.
struct StatusPill: View {
    let isOn: Bool
    let onText: LocalizedStringKey
    let offText: LocalizedStringKey

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: isOn ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
            Text(isOn ? onText : offText)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(isOn ? Color.green : Color.orange)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background((isOn ? Color.green : Color.orange).opacity(0.14), in: Capsule())
    }
}

/// A small hoverable icon button used in panel footers.
struct HoverIconButton: View {
    let symbol: String
    let help: LocalizedStringKey
    var isActive = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isActive ? Color.accentColor : (hovering ? Color.primary : Color.secondary))
                .frame(width: 28, height: 26)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(hovering || isActive ? 0.08 : 0))
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .help(help)
    }
}
