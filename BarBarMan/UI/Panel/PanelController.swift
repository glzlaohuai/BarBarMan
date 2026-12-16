//
//  PanelController.swift
//  BarBarMan
//

import AppKit
import SwiftUI

/// A borderless, non-activating panel that can still become key (for typing in the search
/// field) without stealing focus from the frontmost app — the same trick Spotlight uses.
final class FloatingPanel: NSPanel {
    var onCancel: (() -> Void)?

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        // The SwiftUI content draws its own soft shadow inside a transparent margin.
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        becomesKeyOnlyIfNeeded = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

/// Hosting view that tells its owner when SwiftUI's ideal size changes.
final class SizeReportingHostingView<Content: View>: NSHostingView<Content> {
    var onSizeChange: ((NSSize) -> Void)?

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        let size = fittingSize
        DispatchQueue.main.async { [weak self] in self?.onSizeChange?(size) }
    }
}

@MainActor
final class PanelController: NSObject {
    private unowned let environment: AppEnvironment
    let model: PanelModel

    private var panel: FloatingPanel?
    private var hostingView: SizeReportingHostingView<PanelRootView>?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var refreshTimer: Timer?
    private var openedAt = Date()
    private var generation = 0
    private(set) var isShown = false

    init(environment: AppEnvironment) {
        self.environment = environment
        self.model = PanelModel(environment: environment)
        super.init()
        model.onClose = { [weak self] in self?.close() }
    }

    func toggle() {
        isShown ? close() : show()
    }

    func show() {
        guard !isShown else { return }
        isShown = true
        generation += 1
        openedAt = Date()

        model.prepareForPresentation()
        environment.menuBar.requestRefresh()
        environment.menuBar.captureImages(force: true)

        let panel = makePanelIfNeeded()
        resize(to: hostingView?.fittingSize ?? panel.frame.size)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        panel.makeKey()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isShown else { return }
            withAnimation(Theme.springSnappy) { self.model.isPresented = true }
        }

        environment.menuBar.controlItems.setHighlighted(true)
        installMonitors()
        startLiveRefresh()
    }

    func close(animated: Bool = true) {
        guard isShown else { return }
        isShown = false
        removeMonitors()
        refreshTimer?.invalidate()
        refreshTimer = nil
        environment.menuBar.controlItems.setHighlighted(false)

        // Items the user has now seen lose their "new" badge.
        if Date().timeIntervalSince(openedAt) > 1.5 {
            let shown = Set(model.allItems.map(\.identifier))
            environment.preferences.newItems.subtract(shown)
        }

        let generation = generation
        guard animated, let panel else {
            model.isPresented = false
            panel?.orderOut(nil)
            return
        }
        withAnimation(.easeOut(duration: 0.12)) { model.isPresented = false }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == generation, !self.isShown else { return }
                panel.orderOut(nil)
                panel.alphaValue = 1
            }
        }
    }

    // MARK: Panel construction & layout

    private func makePanelIfNeeded() -> FloatingPanel {
        if let panel { return panel }
        let panel = FloatingPanel()
        panel.onCancel = { [weak self] in self?.close() }
        let hosting = SizeReportingHostingView(rootView: PanelRootView(model: model))
        hosting.sizingOptions = [.intrinsicContentSize]
        hosting.onSizeChange = { [weak self] size in
            guard let self, self.isShown else { return }
            self.resize(to: size)
        }
        panel.contentView = hosting
        self.panel = panel
        self.hostingView = hosting
        return panel
    }

    private func resize(to size: NSSize) {
        guard let panel, size.width > 1, size.height > 1 else { return }
        let frame = targetFrame(for: size)
        if !panel.frame.isNearlyEqual(to: frame, tolerance: 0.5) {
            panel.setFrame(frame, display: true)
        }
    }

    /// Below BarBarMan's icon, kept inside the screen. `size` includes the transparent shadow margin.
    private func targetFrame(for size: NSSize) -> NSRect {
        let margin = PanelRootView.shadowMargin
        let visible = targetVisibleFrame(for: NSSize(width: size.width - margin * 2, height: size.height - margin * 2))
        return visible.insetBy(dx: -margin, dy: -margin)
    }

    /// Frame of the visible panel (without the shadow margin).
    private func targetVisibleFrame(for size: NSSize) -> NSRect {
        let anchor = environment.menuBar.controlItems.mainFrameAppKit
            ?? NSRect(x: (NSScreen.main?.frame.maxX ?? 800) - 200, y: (NSScreen.main?.frame.maxY ?? 800) - 24, width: 24, height: 24)
        let screen = NSScreen.screens.first { $0.frame.contains(NSPoint(x: anchor.midX, y: anchor.midY)) } ?? NSScreen.main
        let screenFrame = screen?.frame ?? .zero
        let menuBarBottom = anchor.minY

        let gap: CGFloat = model.style == .bar ? 3 : 6
        let top = menuBarBottom - gap
        var x: CGFloat
        if model.style == .bar {
            x = anchor.maxX - size.width + 10
        } else {
            x = anchor.midX - size.width / 2
        }
        let margin: CGFloat = 8
        x = min(max(x, screenFrame.minX + margin), screenFrame.maxX - size.width - margin)
        return NSRect(x: x.rounded(), y: (top - size.height).rounded(), width: size.width, height: size.height)
    }

    // MARK: Monitors

    private func installMonitors() {
        removeMonitors()
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            // BarBarMan's own synthetic clicks (e.g. tucking an item back) aren't the user's.
            guard !SyntheticEvents.isSynthetic(event) else { return }
            MainActor.assumeIsolated { self?.handleOutsideClick() }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard !SyntheticEvents.isSynthetic(event) else { return event }
            MainActor.assumeIsolated {
                guard let self else { return }
                if event.window !== self.panel, !self.isClickOnMainIcon() {
                    self.close()
                }
            }
            return event
        }
    }

    private func removeMonitors() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
    }

    private func handleOutsideClick() {
        guard isShown, !isClickOnMainIcon() else { return }
        let location = NSEvent.mouseLocation
        let margin = PanelRootView.shadowMargin
        if let panel, panel.frame.insetBy(dx: margin, dy: margin).contains(location) { return }
        close()
    }

    /// Clicks on BarBarMan's own icon are handled by its toggle action.
    private func isClickOnMainIcon() -> Bool {
        guard let frame = environment.menuBar.controlItems.mainFrameAppKit else { return false }
        return frame.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
    }

    // MARK: Live icons

    private func startLiveRefresh() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isShown, self.environment.settings.liveRefresh else { return }
                self.environment.menuBar.captureImages()
            }
        }
    }
}
