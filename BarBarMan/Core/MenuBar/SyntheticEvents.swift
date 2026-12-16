//
//  SyntheticEvents.swift
//  BarBarMan
//
//  Synthesises the mouse events that rearrange and click menu bar items.
//
//  Moving: macOS lets users rearrange items with a ⌘-drag. We recreate that gesture by
//  posting a ⌘-mouse-down stamped with the moving item's window and a ⌘-mouse-up stamped
//  with its new neighbour. On macOS 26 the events must reach both the session event stream
//  and Control Center (which hosts every item window) directly.
//
//  Clicking: a plain click stamped with the item's window, posted to the session, so the
//  owning app receives a genuine mouse event and opens its menu or popover natively.
//

import AppKit
import CoreGraphics
import os

nonisolated enum ClickButton: Sendable, Hashable {
    case left
    case right
}

@MainActor
final class SyntheticEvents {
    /// Undocumented event field carrying the target window number.
    private static let windowNumberField = CGEventField(rawValue: 0x33)!

    /// High bits stamped on every event BarBarMan posts (low bits are a running counter).
    nonisolated static let userDataTag: Int64 = 0x0BBA_0000_0000_0000

    /// `true` for events BarBarMan synthesised itself.
    nonisolated static func isSynthetic(_ event: NSEvent) -> Bool {
        guard let cgEvent = event.cgEvent else { return false }
        return cgEvent.getIntegerValueField(.eventSourceUserData) & ~0xFFFF_FFFF == userDataTag
    }

    private let source: CGEventSource?
    private var userDataCounter: Int64 = 0

    init() {
        source = CGEventSource(stateID: .hidSystemState)
        source?.localEventsSuppressionInterval = 0
        let permitAll: CGEventFilterMask = [.permitLocalMouseEvents, .permitLocalKeyboardEvents, .permitSystemDefinedEvents]
        source?.setLocalEventsFilterDuringSuppressionState(permitAll, state: .eventSuppressionStateSuppressionInterval)
        source?.setLocalEventsFilterDuringSuppressionState(permitAll, state: .eventSuppressionStateRemoteMouseDrag)
        PrivateAPI.allowBackgroundCursorControl()
    }

    /// Current pointer location in Quartz coordinates.
    var cursorLocation: CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    /// `true` when the user isn't pressing buttons or modifiers and hasn't touched
    /// the mouse/keyboard for a moment. Synthetic ⌘-drags must not overlap real input.
    func isUserIdle() -> Bool {
        let state = CGEventSourceStateID.combinedSessionState
        if CGEventSource.buttonState(state, button: .left) || CGEventSource.buttonState(state, button: .right) {
            return false
        }
        let modifiers: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
        if !CGEventSource.flagsState(state).intersection(modifiers).isEmpty {
            return false
        }
        let anyInput = CGEventType(rawValue: ~0) ?? .null
        return CGEventSource.secondsSinceLastEventType(state, eventType: anyInput) > 0.04
    }

    /// For moves the user is actively waiting on: buttons and modifiers must be released, but a
    /// gently moving mouse only delays us briefly.
    func waitUntilReadyForInteractiveMove() async -> Bool {
        let state = CGEventSourceStateID.combinedSessionState
        let clock = ContinuousClock()
        let hardDeadline = clock.now + .seconds(3)
        let softDeadline = clock.now + .milliseconds(350)
        while clock.now < hardDeadline {
            let buttonsDown = CGEventSource.buttonState(state, button: .left) || CGEventSource.buttonState(state, button: .right)
            let modifiers = !CGEventSource.flagsState(state).intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift]).isEmpty
            if !buttonsDown, !modifiers {
                if clock.now >= softDeadline || CGEventSource.secondsSinceLastEventType(state, eventType: .mouseMoved) > 0.02 {
                    return true
                }
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    func waitUntilUserIdle(timeout: Duration = .seconds(5)) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while clock.now < deadline {
            if isUserIdle() { return true }
            try? await Task.sleep(for: .milliseconds(25))
        }
        return false
    }

    private func mouseEvent(
        _ type: CGEventType, at point: CGPoint, button: CGMouseButton,
        windowID: CGWindowID, pid: pid_t, flags: CGEventFlags
    ) -> CGEvent? {
        guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: button) else {
            return nil
        }
        event.flags = flags
        event.setIntegerValueField(.mouseEventClickState, value: 1)
        event.setIntegerValueField(.eventTargetUnixProcessID, value: Int64(pid))
        event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(windowID))
        event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(windowID))
        event.setIntegerValueField(Self.windowNumberField, value: Int64(windowID))
        userDataCounter = (userDataCounter + 1) & 0xFFFF_FFFF
        event.setIntegerValueField(.eventSourceUserData, value: Self.userDataTag | userDataCounter)
        return event
    }

    /// Simulates a ⌘-drag that drops `windowID` at `point`, next to `targetWindowID`.
    /// `point` may be off-screen (e.g. when tucking an item back behind the separator).
    func postMove(windowID: CGWindowID, targetWindowID: CGWindowID, hostPID: pid_t, at point: CGPoint) async {
        guard let down = mouseEvent(.leftMouseDown, at: point, button: .left, windowID: windowID, pid: hostPID, flags: .maskCommand),
              let up = mouseEvent(.leftMouseUp, at: point, button: .left, windowID: targetWindowID, pid: hostPID, flags: .maskCommand)
        else { return }
        Log.events.debug("move \(windowID) → \(targetWindowID) at \(point.x), \(point.y)")
        down.post(tap: .cgSessionEventTap)
        down.postToPid(hostPID)
        try? await Task.sleep(for: .milliseconds(40))
        up.post(tap: .cgSessionEventTap)
        up.postToPid(hostPID)
        try? await Task.sleep(for: .milliseconds(12))
        up.post(tap: .cgSessionEventTap)
        up.postToPid(hostPID)
    }

    /// Clicks an on-screen menu bar item exactly like the user would.
    func postClick(windowID: CGWindowID, hostPID: pid_t, at point: CGPoint, button: ClickButton, modifiers: NSEvent.ModifierFlags) async {
        let (downType, upType, mouseButton): (CGEventType, CGEventType, CGMouseButton) = switch button {
        case .left: (.leftMouseDown, .leftMouseUp, .left)
        case .right: (.rightMouseDown, .rightMouseUp, .right)
        }
        var flags: CGEventFlags = []
        if modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if modifiers.contains(.control) { flags.insert(.maskControl) }
        if modifiers.contains(.shift) { flags.insert(.maskShift) }
        guard let down = mouseEvent(downType, at: point, button: mouseButton, windowID: windowID, pid: hostPID, flags: flags),
              let up = mouseEvent(upType, at: point, button: mouseButton, windowID: windowID, pid: hostPID, flags: flags)
        else { return }
        Log.events.debug("click \(windowID) at \(point.x), \(point.y)")
        down.post(tap: .cgSessionEventTap)
        try? await Task.sleep(for: .milliseconds(30))
        up.post(tap: .cgSessionEventTap)
    }

    /// Runs `body` with the cursor hidden, then puts it back where the user left it.
    func withCursorPreserved<T>(_ body: () async -> T) async -> T {
        let saved = cursorLocation
        let display = CGMainDisplayID()
        CGDisplayHideCursor(display)
        let result = await body()
        CGWarpMouseCursorPosition(saved)
        CGAssociateMouseAndMouseCursorPosition(1)
        CGDisplayShowCursor(display)
        return result
    }
}
