//
//  MenuBarManager.swift
//  BarBarMan
//
//  The brain: keeps an up-to-date model of the menu bar, decides which items belong to the
//  menu bar / the panel / nowhere, and performs moves and clicks one at a time.
//
//  Layout: `[ tucked … ] [ separator ] [ pinned … ] [ ◆ BarBarMan ] [ Control Center ] [ Clock ]`.
//  BarBarMan's icon sits right next to Control Center so it can never be pushed behind the
//  camera housing; items being shown or pinned land immediately to its left.
//
//  Operations (moves, clicks, sessions) always track items by window ID: an item's
//  `ItemIdentifier` can change while it moves (e.g. once its owning app is resolved), but its
//  window cannot.
//

import AppKit
import Observation
import os

@MainActor
@Observable
final class MenuBarManager {
    // MARK: Dependencies

    @ObservationIgnored let settings: AppSettings
    @ObservationIgnored let preferences: ItemPreferences
    @ObservationIgnored let permissions: PermissionsManager
    @ObservationIgnored let images: ItemImageCache
    @ObservationIgnored let controlItems: ControlItems
    @ObservationIgnored private let events = SyntheticEvents()

    // MARK: Observable state

    /// Every menu bar item, left to right.
    private(set) var items: [MenuBarItem] = []
    /// Windows with a move or click in flight.
    private(set) var busyWindows: Set<CGWindowID> = []
    /// Items a Smart Rule is currently showing in the menu bar.
    private(set) var promotedItems: Set<ItemIdentifier> = []
    private(set) var isPaused = false
    private(set) var hasScanned = false
    /// Areas hidden by a camera housing, in Quartz coordinates.
    private(set) var notchRects: [CGRect] = []

    // MARK: Private types

    private enum Slot: Equatable {
        /// Visible, immediately left of BarBarMan's icon (temporary).
        case show
        /// Visible, immediately left of BarBarMan's icon (permanent).
        case pin
        /// Behind the separator.
        case hide
        /// Immediately left of another item's window.
        case leftOf(CGWindowID)
    }

    private struct TemporarySession {
        let token: UUID
        let windowID: CGWindowID
        /// Where the item goes once its menu closes.
        let restoreSlot: Slot
        /// The item was tucked away before, so it's marked transient until it's back.
        let wasTucked: Bool
        let task: Task<Void, Never>
    }

    // MARK: Private state

    @ObservationIgnored private var resolvedAX: [CGWindowID: AXMenuExtra] = [:]
    @ObservationIgnored private var resolvedSource: [CGWindowID: ItemSource] = [:]
    @ObservationIgnored private var resolveFailures: [CGWindowID: Int] = [:]
    @ObservationIgnored private var nextResolveAttempt: [CGWindowID: Date] = [:]
    @ObservationIgnored private var lastResolve: Date = .distantPast
    @ObservationIgnored private var appCache: [pid_t: ItemSource] = [:]
    @ObservationIgnored private var fallbackIdentifiers: [CGWindowID: ItemIdentifier] = [:]
    @ObservationIgnored private var scanTimer: Timer?
    @ObservationIgnored private var isScanning = false
    @ObservationIgnored private var rescanRequested = false
    @ObservationIgnored private var operationTail: Task<Void, Never>?
    @ObservationIgnored private var session: TemporarySession?
    @ObservationIgnored private var lastCapture: Date = .distantPast
    @ObservationIgnored private var isCapturing = false
    @ObservationIgnored private var restoreCooldown: [ItemIdentifier: Date] = [:]
    @ObservationIgnored private var repairScheduled = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var cachedHostPID: pid_t?
    @ObservationIgnored private var displayBounds: [CGRect] = []

    /// Called when BarBarMan's own icon is clicked.
    @ObservationIgnored var onMainClick: ((ClickButton) -> Void)?
    /// Called when items get new identifiers (e.g. once Screen Recording reveals their names),
    /// so other stores can follow along.
    @ObservationIgnored var onIdentifiersMigrated: (([ItemIdentifier: ItemIdentifier]) -> Void)?

    init(settings: AppSettings, preferences: ItemPreferences, permissions: PermissionsManager, images: ItemImageCache) {
        self.settings = settings
        self.preferences = preferences
        self.permissions = permissions
        self.images = images
        self.controlItems = ControlItems(glyph: settings.glyph)
        controlItems.onClick = { [weak self] button in self?.onMainClick?(button) }
    }

    // MARK: Lifecycle

    func start() {
        updateCollapseState()
        observeSystem()
        scheduleScanTimer()
        requestRefresh()
    }

    func prepareForTermination() {
        scanTimer?.invalidate()
    }

    /// Collapse only once setup is done and we're able to bring items back on demand.
    func updateCollapseState() {
        let collapse = settings.hasCompletedOnboarding && permissions.accessibility && !isPaused
        controlItems.setCollapsed(collapse)
    }

    func setPaused(_ paused: Bool) {
        guard paused != isPaused else { return }
        isPaused = paused
        updateCollapseState()
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            await refresh()
        }
    }

    // MARK: Derived collections

    var regularItems: [MenuBarItem] { items.filter { $0.role == .regular } }
    var systemItems: [MenuBarItem] { items.filter { $0.role == .systemFixed } }
    var mainItem: MenuBarItem? { items.first { $0.role == .ownMain } }
    var separatorItem: MenuBarItem? { items.first { $0.role == .ownSeparator } }

    func isBusy(_ item: MenuBarItem) -> Bool {
        busyWindows.contains(item.windowID)
    }

    /// Right of the separator, i.e. laid out in the visible part of the menu bar.
    func isInVisibleSection(_ item: MenuBarItem) -> Bool {
        guard controlItems.isCollapsed, let separator = separatorItem else { return true }
        return item.frame.minX >= separator.frame.maxX - 1
    }

    /// Actually drawn on screen: not pushed off, not hidden by the camera housing.
    func isActuallyVisible(_ item: MenuBarItem) -> Bool {
        guard item.isOnScreen, isInVisibleSection(item) else { return false }
        let center = CGPoint(x: item.frame.midX, y: item.frame.midY)
        let onDisplay = displayBounds.contains { $0.contains(center) }
        return onDisplay && !notchRects.contains { $0.intersects(item.frame.insetBy(dx: 2, dy: 2)) }
    }

    func section(of item: MenuBarItem) -> ItemSection {
        if isInVisibleSection(item), !preferences.transientItems.contains(item.identifier) {
            return .menuBar
        }
        return preferences.hiddenFromPanel.contains(item.identifier) ? .hidden : .panel
    }

    /// What the panel shows: items tucked into it, plus pinned items the menu bar has no room for.
    var panelItems: [MenuBarItem] {
        let tucked = regularItems.filter { section(of: $0) == .panel }
        return preferences.sortedForPanel(tucked) + overflowingItems
    }

    var menuBarItems: [MenuBarItem] { regularItems.filter { section(of: $0) == .menuBar } }
    var hiddenItems: [MenuBarItem] { regularItems.filter { section(of: $0) == .hidden } }

    /// Pinned items currently hidden by the camera housing or a lack of space.
    var overflowingItems: [MenuBarItem] {
        menuBarItems.filter { !isActuallyVisible($0) && !isBusy($0) }
    }

    func item(for identifier: ItemIdentifier) -> MenuBarItem? {
        items.first { $0.identifier == identifier }
    }

    private func item(windowID: CGWindowID) -> MenuBarItem? {
        items.first { $0.windowID == windowID }
    }

    // MARK: Scanning

    func requestRefresh() {
        Task { await refresh() }
    }

    /// Rescans the menu bar. If a scan is already running, waits for a fresh one to finish.
    func refresh() async {
        if isScanning {
            rescanRequested = true
            while isScanning {
                try? await Task.sleep(for: .milliseconds(20))
            }
            return
        }
        isScanning = true
        defer { isScanning = false }
        repeat {
            rescanRequested = false
            await performScan()
        } while rescanRequested
    }

    private var hostPID: pid_t? {
        if let cachedHostPID, NSRunningApplication(processIdentifier: cachedHostPID)?.isTerminated == false {
            return cachedHostPID
        }
        cachedHostPID = NSRunningApplication.runningApplications(withBundleIdentifier: MenuBarConstants.controlCenterBundleID)
            .first?.processIdentifier
        return cachedHostPID
    }

    private func fetchWindows() async -> [WindowInfo] {
        let host = hostPID
        return await Task.detached(priority: .userInitiated) {
            WindowList.menuBarItemWindows(hostPID: host)
        }.value
    }

    private func ownRole(for window: WindowInfo) -> ItemRole? {
        if window.title == ControlItems.mainAutosaveName { return .ownMain }
        if window.title == ControlItems.separatorAutosaveName { return .ownSeparator }
        // Without Screen Recording there are no titles; fall back to geometry. The separator's
        // local width can differ from the server's clamped width, so match its right edge only.
        if let main = controlItems.mainFrameQuartz, window.frame.isNearlyEqual(to: main) { return .ownMain }
        if let separator = controlItems.separatorFrameQuartz,
           abs(window.frame.maxX - separator.maxX) <= 1, abs(window.frame.minY - separator.minY) <= 1,
           abs(window.frame.height - separator.height) <= 1, window.frame.width >= min(separator.width, 1000) - 1 {
            return .ownSeparator
        }
        return nil
    }

    private func performScan() async {
        var windows = await fetchWindows()
        pruneCaches(liveIDs: Set(windows.map(\.windowID)))

        let now = Date()
        let unresolved = windows.filter {
            ownRole(for: $0) == nil && resolvedSource[$0.windowID] == nil
                && (nextResolveAttempt[$0.windowID] ?? .distantPast) <= now
        }
        // Resolving while items are being dragged around would pair windows with the wrong apps.
        if !unresolved.isEmpty, permissions.accessibility, busyWindows.isEmpty, now.timeIntervalSince(lastResolve) > 0.8 {
            lastResolve = now
            await resolveSources(before: windows)
            windows = await fetchWindows()
            for window in unresolved where resolvedSource[window.windowID] == nil {
                let failures = (resolveFailures[window.windowID] ?? 0) + 1
                resolveFailures[window.windowID] = failures
                // Back off 1, 2, 4 … 30 seconds; apps that are busy launching answer later.
                nextResolveAttempt[window.windowID] = now.addingTimeInterval(min(30, pow(2, Double(failures - 1))))
            }
        }

        displayBounds = CGDirectDisplayID.activeDisplays().map { CGDisplayBounds($0) }
        let notches = Self.computeNotchRects()
        if notches != notchRects { notchRects = notches }

        let built = buildItems(from: windows)
        migrateIdentifiers(from: items, to: built)
        if built != items { items = built }
        hasScanned = true
        afterScan()
    }

    private func pruneCaches(liveIDs: Set<CGWindowID>) {
        resolvedAX = resolvedAX.filter { liveIDs.contains($0.key) }
        resolvedSource = resolvedSource.filter { liveIDs.contains($0.key) }
        resolveFailures = resolveFailures.filter { liveIDs.contains($0.key) }
        nextResolveAttempt = nextResolveAttempt.filter { liveIDs.contains($0.key) }
        fallbackIdentifiers = fallbackIdentifiers.filter { liveIDs.contains($0.key) }

        // Control Center sometimes keeps serving the item of an app that has quit; forget its owner.
        for (windowID, source) in resolvedSource where NSRunningApplication(processIdentifier: source.pid) == nil {
            resolvedSource[windowID] = nil
            resolvedAX[windowID] = nil
        }
    }

    private func resolveSources(before: [WindowInfo]) async {
        let me = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications.compactMap { app -> RunningAppSnapshot? in
            guard app.processIdentifier != me, !app.isTerminated else { return nil }
            return RunningAppSnapshot(
                pid: app.processIdentifier,
                bundleID: app.bundleIdentifier,
                name: app.localizedName ?? app.bundleIdentifier ?? "App",
                bundleURL: app.bundleURL
            )
        }
        let extras = await SourceResolver.collectExtras(from: apps)

        // Only trust windows that didn't move while apps were being asked about their items.
        let after = await fetchWindows()
        let framesBefore = Dictionary(before.map { ($0.windowID, $0.frame) }, uniquingKeysWith: { first, _ in first })
        let stable = after.filter { window in
            ownRole(for: window) == nil && framesBefore[window.windowID].map { $0.isNearlyEqual(to: window.frame) } == true
        }
        let matches = SourceResolver.match(windows: stable, extras: extras)
        let appsByPID = Dictionary(apps.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        for (windowID, extra) in matches where resolvedSource[windowID] == nil {
            resolvedAX[windowID] = extra
            if let source = source(for: extra.pid, snapshot: appsByPID[extra.pid]) {
                resolvedSource[windowID] = source
                resolveFailures[windowID] = nil
                nextResolveAttempt[windowID] = nil
            }
        }
        Log.menuBar.debug("Resolved \(matches.count) item(s) from \(extras.count) AX extras across \(apps.count) apps")
    }

    private func source(for pid: pid_t, snapshot: RunningAppSnapshot?) -> ItemSource? {
        if let cached = appCache[pid] { return cached }
        guard let snapshot else { return nil }
        // Helper apps (e.g. "Lark Helper" inside Lark.app) are presented under their parent app.
        let outerURL = snapshot.bundleURL.map(Self.outermostAppBundle(of:))
        var name = snapshot.name
        if let outerURL, outerURL != snapshot.bundleURL {
            name = FileManager.default.displayName(atPath: outerURL.path).replacingOccurrences(of: ".app", with: "")
        }
        let source = ItemSource(
            pid: pid,
            bundleID: snapshot.bundleID,
            name: name,
            bundleURL: outerURL ?? snapshot.bundleURL,
            isElectron: SourceResolver.isElectronApp(at: outerURL ?? snapshot.bundleURL)
        )
        appCache[pid] = source
        return source
    }

    private static func outermostAppBundle(of url: URL) -> URL {
        let components = url.pathComponents
        guard let index = components.firstIndex(where: { $0.hasSuffix(".app") }) else { return url }
        return URL(fileURLWithPath: NSString.path(withComponents: Array(components[...index])))
    }

    private func buildItems(from windows: [WindowInfo]) -> [MenuBarItem] {
        // How many items each app owns, to disambiguate names.
        var countsByNamespace: [String: Int] = [:]
        for window in windows {
            if let source = resolvedSource[window.windowID] {
                countsByNamespace[source.bundleID ?? source.name, default: 0] += 1
            }
        }

        // Without titles or Accessibility we can't recognise Clock and Control Center by name,
        // but macOS always keeps them as the two rightmost items.
        let anonymous = windows.allSatisfy { ($0.title ?? "").isEmpty } && resolvedAX.isEmpty
        let rightmostIDs = Set(windows.filter { ownRole(for: $0) == nil }.suffix(2).map(\.windowID))

        var seenIdentifiers = Set<ItemIdentifier>()
        var ordinalByNamespace: [String: Int] = [:]
        return windows.map { window in
            let ax = resolvedAX[window.windowID]
            let source = resolvedSource[window.windowID]

            var role = ownRole(for: window) ?? .regular
            if role == .regular {
                if let title = window.title, MenuBarConstants.isFixedSystemTitle(title) {
                    role = .systemFixed
                } else if let identifier = ax?.identifier, MenuBarConstants.isFixedSystemAXIdentifier(identifier) {
                    role = .systemFixed
                } else if anonymous, rightmostIDs.contains(window.windowID) {
                    role = .systemFixed
                }
            }

            var identifier: ItemIdentifier
            if let source {
                let namespace = source.bundleID ?? source.name
                let ordinal = ordinalByNamespace[namespace, default: 0]
                ordinalByNamespace[namespace] = ordinal + 1
                let fallback = ItemIdentifier(namespace: namespace, key: "#\(ordinal)")
                if let title = window.title, !title.isEmpty {
                    identifier = ItemIdentifier(namespace: namespace, key: title)
                } else if let axIdentifier = ax?.identifier {
                    identifier = ItemIdentifier(namespace: namespace, key: axIdentifier)
                } else {
                    identifier = fallback
                }
                fallbackIdentifiers[window.windowID] = fallback
            } else {
                // Unknown owner: an identity that is unique but deliberately not persistent.
                identifier = ItemIdentifier(namespace: ItemIdentifier.unresolvedNamespace, key: "\(window.windowID)")
            }
            if seenIdentifiers.contains(identifier) {
                identifier = ItemIdentifier(namespace: identifier.namespace, key: "\(identifier.rawValue)#\(window.windowID)")
            }
            seenIdentifiers.insert(identifier)

            let namespace = source.map { $0.bundleID ?? $0.name } ?? ""
            let name = displayName(window: window, source: source, ax: ax, role: role,
                                   siblings: countsByNamespace[namespace] ?? 1,
                                   ordinal: max(0, (ordinalByNamespace[namespace] ?? 1) - 1))
            return MenuBarItem(
                windowID: window.windowID,
                frame: window.frame,
                windowTitle: window.title,
                isOnScreen: window.isOnScreen,
                source: source,
                axTitle: ax?.title,
                axDescription: ax?.descriptionText,
                axIdentifier: ax?.identifier,
                identifier: identifier,
                role: role,
                displayName: name
            )
        }
    }

    /// Keeps preferences attached to an item when its identifier changes: when its app gets
    /// resolved, when Screen Recording reveals its real name, or when items of one app reorder.
    private func migrateIdentifiers(from old: [MenuBarItem], to new: [MenuBarItem]) {
        var mapping: [ItemIdentifier: ItemIdentifier] = [:]
        let previous = Dictionary(old.map { ($0.windowID, $0.identifier) }, uniquingKeysWith: { first, _ in first })
        for item in new where item.role == .regular && !item.identifier.isUnresolved {
            if let before = previous[item.windowID], before != item.identifier {
                mapping[before] = item.identifier
            }
            // After a relaunch the real name may be known for the first time; adopt anything
            // saved under the position-based fallback.
            if let fallback = fallbackIdentifiers[item.windowID], fallback != item.identifier, mapping[fallback] == nil,
               preferences.hasData(for: fallback), !preferences.hasData(for: item.identifier) {
                mapping[fallback] = item.identifier
            }
        }
        mapping = mapping.filter { $0.key != $0.value }
        guard !mapping.isEmpty else { return }
        Log.menuBar.info("Migrating \(mapping.count) item identifier(s)")
        preferences.migrate(mapping)
        images.migrate(mapping)
        promotedItems = Set(promotedItems.map { mapping[$0] ?? $0 })
        restoreCooldown = Dictionary(restoreCooldown.map { (mapping[$0.key] ?? $0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
        onIdentifiersMigrated?(mapping)
    }

    private func displayName(window: WindowInfo, source: ItemSource?, ax: AXMenuExtra?, role: ItemRole, siblings: Int, ordinal: Int) -> String {
        switch role {
        case .ownMain: return "BarBarMan"
        case .ownSeparator: return String(localized: "BarBarMan Divider")
        default: break
        }
        if source?.isControlCenter == true || role == .systemFixed {
            return ax?.descriptionText ?? ax?.title ?? Self.prettify(window.title) ?? String(localized: "System Item")
        }
        if source?.bundleID == MenuBarConstants.textInputBundleID {
            return String(localized: "Input Sources")
        }
        let base = source?.name ?? Self.prettify(window.title) ?? String(localized: "Unknown Item")
        guard siblings > 1 else { return base }
        if let detail = ax?.descriptionText ?? ax?.help, detail != base, detail.count <= 24 {
            return "\(base) · \(detail)"
        }
        return ordinal == 0 ? base : "\(base) \(ordinal + 1)"
    }

    private static func prettify(_ title: String?) -> String? {
        guard let title, !title.isEmpty, !title.hasPrefix("Item-") else { return nil }
        return title
    }

    /// Cheap refresh of frames only (no Accessibility), used between steps of an operation.
    private func refreshFrames() async {
        let windows = await fetchWindows()
        let built = buildItems(from: windows)
        migrateIdentifiers(from: items, to: built)
        if built != items { items = built }
    }

    private func afterScan() {
        let regular = regularItems

        if settings.hasCompletedOnboarding {
            let identifiers = Set(regular.map(\.identifier).filter { !$0.isUnresolved })
            let unseen = identifiers.subtracting(preferences.knownItems)
            if !unseen.isEmpty {
                preferences.knownItems.formUnion(unseen)
                preferences.newItems.formUnion(unseen)
                if settings.newItemPolicy == .menuBar, controlItems.isCollapsed {
                    for identifier in unseen { setSection(.menuBar, for: identifier) }
                }
            }
        }

        preferences.registerPanelOrder(regular.filter { section(of: $0) != .menuBar && !$0.identifier.isUnresolved })

        // Respect manual ⌘-drags: an item the user dragged into the visible area is pinned.
        // Only meaningful while collapsed — when paused, everything is "visible".
        if controlItems.isCollapsed, separatorItem != nil {
            for item in regular where isInVisibleSection(item)
                && preferences.hiddenFromPanel.contains(item.identifier)
                && !preferences.transientItems.contains(item.identifier)
                && !isBusy(item) {
                preferences.hiddenFromPanel.remove(item.identifier)
            }
        }

        restoreStrandedItems()
        repairMainIconIfNeeded()
    }

    private static func computeNotchRects() -> [CGRect] {
        NSScreen.screens.compactMap { screen in
            guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { return nil }
            let height = ScreenSpace.menuBarHeight(for: screen)
            let rect = CGRect(x: left.maxX, y: screen.frame.maxY - height, width: right.minX - left.maxX, height: height)
            return ScreenSpace.toQuartz(rect)
        }
    }

    // MARK: Observation of the system

    private func scheduleScanTimer() {
        scanTimer?.invalidate()
        scanTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.requestRefresh() }
        }
        scanTimer?.tolerance = 0.5
    }

    private func observeSystem() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                let pid = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let pid { self.appCache[pid] = nil }
                    // A new app may own items we couldn't resolve yet: retry them right away.
                    self.nextResolveAttempt.removeAll()
                    // Status items show up a moment after an app launches.
                    for delay in [0.6, 2.0, 5.0] {
                        Task {
                            try? await Task.sleep(for: .seconds(delay))
                            self.requestRefresh()
                        }
                    }
                }
            })
        }
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.requestRefresh() }
        })
        observers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.requestRefresh() }
        })
        // Don't poll the WindowServer while the displays are asleep.
        observers.append(center.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scanTimer?.invalidate()
                self?.scanTimer = nil
            }
        })
        observers.append(center.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scheduleScanTimer()
                self?.requestRefresh()
            }
        })
    }

    // MARK: Operation queue

    /// Moves and clicks are performed strictly one after another.
    private func enqueue(_ operation: @escaping @MainActor () async -> Void) {
        let previous = operationTail
        operationTail = Task { @MainActor in
            await previous?.value
            await operation()
        }
    }

    private func markBusy(_ windowID: CGWindowID) { busyWindows.insert(windowID) }
    private func clearBusy(_ windowID: CGWindowID) { busyWindows.remove(windowID) }

    // MARK: Activation (the core interaction)

    /// Opens an item's menu exactly as if it had been clicked in the menu bar.
    func activate(_ item: MenuBarItem, button: ClickButton = .left, modifiers: NSEvent.ModifierFlags = []) {
        guard permissions.accessibility else {
            permissions.request(.accessibility)
            return
        }
        let windowID = item.windowID
        preferences.newItems.remove(item.identifier)
        enqueue { [weak self] in
            await self?.performActivate(windowID, button: button, modifiers: modifiers)
        }
    }

    private func performActivate(_ windowID: CGWindowID, button: ClickButton, modifiers: NSEvent.ModifierFlags) async {
        // Clicking the item that's already out again keeps its original way home.
        var inherited: TemporarySession?
        if let current = session {
            if current.windowID == windowID {
                current.task.cancel()
                session = nil
                inherited = current
            } else {
                await endSession(token: current.token)
            }
        }

        await refreshFrames()
        guard let item = item(windowID: windowID), let host = hostPID else { return }
        markBusy(windowID)
        defer { clearBusy(windowID) }

        var restoreSlot = inherited?.restoreSlot
        var wasTucked = inherited?.wasTucked ?? false

        if inherited == nil {
            let tucked = !isInVisibleSection(item)
            let overflowing = !tucked && !isActuallyVisible(item)
            if tucked || overflowing {
                let neighbour = rightNeighbour(of: item)
                if tucked { preferences.transientItems.insert(item.identifier) }
                guard await move(windowID, to: .show) else {
                    Log.menuBar.error("Couldn't bring \(item.identifier.rawValue) into view; falling back to AXPress")
                    await recoverFromFailedShow(windowID, wasTucked: tucked)
                    if button == .left, let element = resolvedAX[windowID]?.element {
                        await AXBridge.press(element)
                    }
                    return
                }
                wasTucked = tucked
                if let neighbour {
                    restoreSlot = .leftOf(neighbour.windowID)
                } else {
                    restoreSlot = tucked ? .hide : .pin
                }
                await waitForStableLayout()
            }
        }

        await refreshFrames()
        guard let shown = self.item(windowID: windowID) else { return }

        // Watch the owning app (or, if unknown, anything that opens near the item).
        var trackingPIDs: Set<pid_t>?
        if let pid = shown.source?.pid { trackingPIDs = [host, pid] }
        let tracker = MenuTracker(pids: trackingPIDs, near: shown.frame)

        if button == .left, modifiers.isEmpty, shown.source?.isElectron == true, let element = resolvedAX[windowID]?.element {
            // Chromium-based items ignore synthetic clicks but honour AXPress.
            await AXBridge.press(element)
        } else {
            let point = CGPoint(x: shown.frame.midX, y: shown.frame.midY)
            await events.withCursorPreserved {
                await events.postClick(windowID: windowID, hostPID: host, at: point, button: button, modifiers: modifiers)
            }
        }

        // Already visible before the click: nothing to undo.
        guard let restoreSlot else { return }
        if promotedItems.contains(shown.identifier) { return }
        if !settings.restoreAfterUse {
            // The user prefers items to stay out after use: it's pinned now.
            if wasTucked { preferences.transientItems.remove(shown.identifier) }
            return
        }

        let token = UUID()
        let task = Task { [weak self] in
            let opened = await tracker.waitForOpen(timeout: .milliseconds(1500))
            if opened {
                await tracker.waitForClose(limit: .seconds(600))
            } else {
                try? await Task.sleep(for: .seconds(1.2))
            }
            guard !Task.isCancelled else { return }
            self?.enqueue { [weak self] in await self?.endSession(token: token) }
        }
        session = TemporarySession(token: token, windowID: windowID, restoreSlot: restoreSlot, wasTucked: wasTucked, task: task)
    }

    /// The next item to the right — where an item returns to after being shown temporarily.
    private func rightNeighbour(of item: MenuBarItem) -> MenuBarItem? {
        guard let neighbour = items.first(where: { $0.windowID != item.windowID && $0.frame.minX >= item.frame.maxX - 1 }),
              neighbour.role != .systemFixed
        else { return nil }
        return neighbour
    }

    /// A ⌘-drag into view didn't land where expected; make sure a tucked item isn't left
    /// stranded in the menu bar.
    private func recoverFromFailedShow(_ windowID: CGWindowID, wasTucked: Bool) async {
        await refreshFrames()
        guard wasTucked, let item = item(windowID: windowID) else { return }
        if isInVisibleSection(item) {
            // It landed somewhere unusable (e.g. behind the camera housing): tuck it back.
            // If that fails too it stays transient, and housekeeping retries later.
            if await move(windowID, to: .hide), let after = self.item(windowID: windowID), !isInVisibleSection(after) {
                preferences.transientItems.remove(after.identifier)
            }
        } else {
            preferences.transientItems.remove(item.identifier)
        }
    }

    /// Ends the current temporary session (only if `token` matches), moving the item back.
    private func endSession(token: UUID) async {
        guard let current = session, current.token == token else { return }
        session = nil
        current.task.cancel()
        guard let item = item(windowID: current.windowID), !promotedItems.contains(item.identifier) else { return }

        markBusy(current.windowID)
        defer { clearBusy(current.windowID) }
        _ = await events.waitUntilUserIdle(timeout: .seconds(8))

        var slot = current.restoreSlot
        if current.wasTucked, case .leftOf(let neighbourID) = slot {
            // A tucked item must go back behind the separator. If its old neighbour has since
            // left the tucked area (or quit), use the separator itself.
            if let neighbour = self.item(windowID: neighbourID), !isInVisibleSection(neighbour) || neighbour.role == .ownSeparator {
                // keep slot
            } else {
                slot = .hide
            }
        }
        var restored = await move(current.windowID, to: slot)
        if !restored, slot != .hide, current.wasTucked {
            restored = await move(current.windowID, to: .hide)
        }
        if current.wasTucked, let after = self.item(windowID: current.windowID), !isInVisibleSection(after) {
            preferences.transientItems.remove(after.identifier)
        }
    }

    // MARK: Sections

    func setSection(_ section: ItemSection, for item: MenuBarItem) {
        setSection(section, for: item.identifier)
    }

    func setSection(_ section: ItemSection, for identifier: ItemIdentifier) {
        guard permissions.accessibility else {
            permissions.request(.accessibility)
            return
        }
        enqueue { [weak self] in
            guard let self, let item = self.item(for: identifier) else { return }
            await self.performSetSection(section, windowID: item.windowID)
        }
    }

    private func performSetSection(_ section: ItemSection, windowID: CGWindowID) async {
        if let current = session, current.windowID == windowID {
            current.task.cancel()
            session = nil
        }
        guard let item = item(windowID: windowID) else { return }
        let identifier = item.identifier
        markBusy(windowID)
        defer { clearBusy(windowID) }

        switch section {
        case .menuBar:
            preferences.hiddenFromPanel.remove(identifier)
            preferences.newItems.remove(identifier)
            if await move(windowID, to: .pin), let after = self.item(windowID: windowID) {
                preferences.transientItems.remove(after.identifier)
            }
        case .panel, .hidden:
            if section == .hidden {
                preferences.hiddenFromPanel.insert(identifier)
            } else {
                preferences.hiddenFromPanel.remove(identifier)
            }
            if promotedItems.contains(identifier) {
                // A rule is showing it right now; it'll be tucked away when the rule ends.
                preferences.transientItems.insert(identifier)
                return
            }
            if await move(windowID, to: .hide), let after = self.item(windowID: windowID), !isInVisibleSection(after) {
                preferences.transientItems.remove(after.identifier)
            }
        }
    }

    /// Reorders pinned items: places `identifier` immediately left of `target` (or next to BarBarMan).
    func placeInMenuBar(_ identifier: ItemIdentifier, before target: ItemIdentifier?) {
        enqueue { [weak self] in
            guard let self, let item = self.item(for: identifier) else { return }
            let windowID = item.windowID
            self.markBusy(windowID)
            defer { self.clearBusy(windowID) }
            self.preferences.hiddenFromPanel.remove(identifier)
            let slot: Slot = if let target, let targetItem = self.item(for: target) { .leftOf(targetItem.windowID) } else { .pin }
            if await self.move(windowID, to: slot), let after = self.item(windowID: windowID) {
                self.preferences.transientItems.remove(after.identifier)
            }
        }
    }

    /// Applies the initial layout chosen during onboarding, in line with other operations.
    func applyInitialLayout(keepingVisible keep: Set<ItemIdentifier>, progress: @escaping (Double) -> Void) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            enqueue { [weak self] in
                await self?.performInitialLayout(keep: keep, progress: progress)
                continuation.resume()
            }
        }
    }

    private func performInitialLayout(keep: Set<ItemIdentifier>, progress: @escaping (Double) -> Void) async {
        progress(0)
        await refresh()
        // Everything present now is known — only items appearing later count as new.
        preferences.knownItems.formUnion(regularItems.map(\.identifier).filter { !$0.isUnresolved })
        settings.hasCompletedOnboarding = true
        updateCollapseState()
        try? await Task.sleep(for: .milliseconds(400))
        await refresh()

        let regular = regularItems
        let toPin = regular.filter { keep.contains($0.identifier) && !isInVisibleSection($0) }.map(\.windowID)
        let toHide = regular.filter { !keep.contains($0.identifier) && isInVisibleSection($0) }.map(\.windowID)
        let total = max(1, toPin.count + toHide.count)
        var done = 0
        for (windowID, slot) in toPin.map({ ($0, Slot.pin) }) + toHide.map({ ($0, Slot.hide) }) {
            markBusy(windowID)
            _ = await move(windowID, to: slot)
            clearBusy(windowID)
            done += 1
            progress(Double(done) / Double(total))
        }
        preferences.registerPanelOrder(regularItems.filter { !keep.contains($0.identifier) && !$0.identifier.isUnresolved })
        await refresh()
        progress(1)
    }

    // MARK: Smart Rules

    func applyPromotions(_ desired: Set<ItemIdentifier>) {
        guard desired != promotedItems, permissions.accessibility, controlItems.isCollapsed else { return }
        enqueue { [weak self] in await self?.performPromotions(desired) }
    }

    private func performPromotions(_ desired: Set<ItemIdentifier>) async {
        let added = desired.subtracting(promotedItems)
        let removed = promotedItems.subtracting(desired)
        promotedItems = desired

        for identifier in added {
            guard let item = item(for: identifier), !isInVisibleSection(item) else { continue }
            let windowID = item.windowID
            if let current = session, current.windowID == windowID {
                // The rule takes over this item.
                current.task.cancel()
                session = nil
            }
            markBusy(windowID)
            preferences.transientItems.insert(identifier)
            if !(await move(windowID, to: .pin)) {
                await recoverFromFailedShow(windowID, wasTucked: true)
            }
            clearBusy(windowID)
        }
        for identifier in removed where preferences.transientItems.contains(identifier) {
            guard let item = item(for: identifier), session?.windowID != item.windowID else { continue }
            let windowID = item.windowID
            markBusy(windowID)
            if await move(windowID, to: .hide), let after = self.item(windowID: windowID), !isInVisibleSection(after) {
                preferences.transientItems.remove(after.identifier)
            }
            clearBusy(windowID)
        }
    }

    // MARK: Housekeeping

    /// Items left in the menu bar by a crash, a quit or a failed move go back into the panel.
    private func restoreStrandedItems() {
        guard controlItems.isCollapsed, permissions.accessibility, separatorItem != nil else { return }
        let now = Date()
        for identifier in preferences.transientItems {
            // Not running right now: keep the flag for when it comes back.
            guard let item = item(for: identifier) else { continue }
            guard session?.windowID != item.windowID, !promotedItems.contains(identifier), !isBusy(item) else { continue }
            guard isInVisibleSection(item) else {
                preferences.transientItems.remove(identifier)
                continue
            }
            guard (restoreCooldown[identifier] ?? .distantPast) < now else { continue }
            restoreCooldown[identifier] = now.addingTimeInterval(20)

            let windowID = item.windowID
            enqueue { [weak self] in
                guard let self, self.session?.windowID != windowID,
                      let current = self.item(windowID: windowID),
                      !self.promotedItems.contains(current.identifier),
                      self.preferences.transientItems.contains(current.identifier),
                      self.isInVisibleSection(current)
                else { return }
                self.markBusy(windowID)
                defer { self.clearBusy(windowID) }
                if await self.move(windowID, to: .hide), let after = self.item(windowID: windowID), !self.isInVisibleSection(after) {
                    self.preferences.transientItems.remove(after.identifier)
                }
            }
        }
    }

    private func isMainIconTucked() -> Bool {
        guard controlItems.isCollapsed, let main = mainItem, let separator = separatorItem else { return false }
        return main.frame.maxX <= separator.frame.minX + 1
    }

    /// If the user ⌘-drags BarBarMan's icon behind the separator, bring it back.
    private func repairMainIconIfNeeded() {
        guard !repairScheduled, permissions.accessibility, isMainIconTucked() else { return }
        repairScheduled = true
        Log.menuBar.notice("BarBarMan's icon ended up behind the separator; repairing")
        enqueue { [weak self] in
            guard let self else { return }
            defer { self.repairScheduled = false }
            await self.refreshFrames()
            guard self.isMainIconTucked(), let main = self.mainItem,
                  let firstVisible = self.items.first(where: { self.isInVisibleSection($0) && $0.role != .ownSeparator && $0.windowID != main.windowID })
            else { return }
            _ = await self.move(main.windowID, to: .leftOf(firstVisible.windowID))
        }
    }

    // MARK: Moving

    private func isSatisfied(_ item: MenuBarItem, slot: Slot) -> Bool {
        guard let main = mainItem, let separator = separatorItem else { return false }
        switch slot {
        case .show:
            return item.frame.minX >= separator.frame.maxX - 1 && item.frame.maxX <= main.frame.minX + 1 && isActuallyVisible(item)
        case .pin:
            return item.frame.minX >= separator.frame.maxX - 1 && item.frame.maxX <= main.frame.minX + 1
        case .hide:
            return item.frame.maxX <= separator.frame.minX + 1
        case .leftOf(let targetID):
            guard let target = self.item(windowID: targetID) else { return false }
            return abs(item.frame.maxX - target.frame.minX) < 1.5
        }
    }

    private func destination(for slot: Slot) -> (windowID: CGWindowID, point: CGPoint)? {
        guard let main = mainItem, let separator = separatorItem else { return nil }
        switch slot {
        case .show, .pin:
            return (main.windowID, CGPoint(x: main.frame.minX, y: main.frame.midY))
        case .hide:
            return (separator.windowID, CGPoint(x: separator.frame.minX, y: separator.frame.midY))
        case .leftOf(let targetID):
            guard let target = item(windowID: targetID) else { return nil }
            return (target.windowID, CGPoint(x: target.frame.minX, y: target.frame.midY))
        }
    }

    @discardableResult
    private func move(_ windowID: CGWindowID, to slot: Slot) async -> Bool {
        let interactive = slot == .show
        for attempt in 1 ... 3 {
            await refreshFrames()
            guard let item = item(windowID: windowID), item.role == .regular || item.role == .ownMain else { return false }
            if isSatisfied(item, slot: slot) { return true }
            let ready = interactive
                ? await events.waitUntilReadyForInteractiveMove()
                : await events.waitUntilUserIdle()
            guard ready else {
                Log.menuBar.notice("User busy; postponing move of window \(windowID)")
                return false
            }
            await waitForStableLayout()
            await refreshFrames()
            guard let current = self.item(windowID: windowID), let host = hostPID,
                  let destination = destination(for: slot)
            else { return false }
            if isSatisfied(current, slot: slot) { return true }

            let before = current.frame
            await events.withCursorPreserved {
                await events.postMove(windowID: windowID, targetWindowID: destination.windowID,
                                      hostPID: host, at: destination.point)
                _ = await waitForFrameChange(of: windowID, from: before, timeout: .milliseconds(700))
            }
            await refreshFrames()
            if let moved = self.item(windowID: windowID), isSatisfied(moved, slot: slot) {
                return true
            }
            Log.menuBar.info("Move attempt \(attempt) for window \(windowID) didn't land")
            try? await Task.sleep(for: .milliseconds(150 * attempt))
        }
        return false
    }

    private func waitForFrameChange(of windowID: CGWindowID, from frame: CGRect, timeout: Duration) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        let host = hostPID
        while clock.now < deadline {
            let windows = await Task.detached { WindowList.menuBarItemWindows(hostPID: host) }.value
            if let window = windows.first(where: { $0.windowID == windowID }), !window.frame.isNearlyEqual(to: frame) {
                return true
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    /// Waits until the menu bar stops reflowing (e.g. while the privacy indicator animates in).
    private func waitForStableLayout(timeout: Duration = .milliseconds(800)) async {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        var previous = await fetchWindows().map(\.frame)
        while clock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
            let current = await fetchWindows().map(\.frame)
            if current == previous { return }
            previous = current
        }
    }

    // MARK: Images

    /// Captures fresh snapshots of every item (throttled).
    func captureImages(force: Bool = false) {
        guard settings.iconMode == .live, permissions.screenRecording || permissions.screenRecordingNeedsRelaunch,
              !isCapturing, force || Date().timeIntervalSince(lastCapture) > 1.5
        else { return }
        var skip = busyWindows
        if let session { skip.insert(session.windowID) }
        let targets = items
            .filter { ($0.role == .regular || $0.role == .systemFixed) && !skip.contains($0.windowID) && !$0.identifier.isUnresolved }
            .map { (id: $0.windowID, frame: $0.frame) }
        guard !targets.isEmpty else { return }
        let identifiers = Dictionary(items.map { ($0.windowID, $0.identifier) }, uniquingKeysWith: { first, _ in first })

        isCapturing = true
        lastCapture = Date()
        Task {
            let icons = await Task.detached(priority: .userInitiated) {
                ItemImageCapture.capture(targets)
            }.value
            var mapped: [ItemIdentifier: CapturedIcon] = [:]
            for (windowID, icon) in icons {
                // The identifier may have changed while capturing; use the window's current one.
                if let identifier = item(windowID: windowID)?.identifier ?? identifiers[windowID] {
                    mapped[identifier] = icon
                }
            }
            images.store(mapped)
            isCapturing = false
        }
    }
}

nonisolated extension ItemIdentifier {
    static let unresolvedNamespace = "unresolved"

    /// Items whose owning app isn't known yet get a throwaway identity that is never persisted.
    var isUnresolved: Bool { namespace == Self.unresolvedNamespace }
}

nonisolated extension CGRect {
    func isNearlyEqual(to other: CGRect, tolerance: CGFloat = 1) -> Bool {
        abs(minX - other.minX) <= tolerance && abs(minY - other.minY) <= tolerance
            && abs(width - other.width) <= tolerance && abs(height - other.height) <= tolerance
    }
}
