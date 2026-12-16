//
//  PermissionsSettingsView.swift
//  BarBarMan
//

import AppKit
import SwiftUI

struct PermissionsSettingsView: View {
    let environment: AppEnvironment

    var body: some View {
        let permissions = environment.permissions

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Privacy & Permissions")
                        .font(.title3.weight(.semibold))
                    Text("BarBarMan works entirely on your Mac. It never records your screen or sends anything anywhere.")
                        .foregroundStyle(.secondary)
                }

                PermissionCard(
                    kind: .accessibility,
                    isGranted: permissions.accessibility,
                    isRequired: true,
                    permissions: permissions
                )

                PermissionCard(
                    kind: .screenRecording,
                    isGranted: permissions.screenRecording,
                    isRequired: false,
                    permissions: permissions
                )

                if permissions.screenRecordingNeedsRelaunch {
                    HStack(spacing: 12) {
                        Image(systemName: "arrow.clockwise.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.blue)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Relaunch to finish").font(.headline)
                            Text("macOS applies Screen Recording access after BarBarMan restarts.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Relaunch BarBarMan") { PermissionsManager.relaunch() }
                            .buttonStyle(.glassProminent)
                    }
                    .padding(16)
                    .background(.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: Theme.cardCornerRadius, style: .continuous))
                }

                Label("About the purple indicator: macOS shows it in the menu bar whenever an app captures screen content. BarBarMan only captures the small windows of menu bar items, and only while the panel or Settings is open.", systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(24)
        }
    }
}

struct PermissionCard: View {
    let kind: PermissionKind
    let isGranted: Bool
    let isRequired: Bool
    let permissions: PermissionsManager

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            SymbolBadge(symbol: kind.symbol, color: kind.color, size: 36)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(kind.title).font(.headline)
                    Text(isRequired ? "Required" : "Recommended")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                }
                Text(kind.explanation)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 8) {
                StatusPill(isOn: isGranted, onText: "Allowed", offText: "Not Allowed")
                if isGranted {
                    Button("Open Settings") { permissions.openSettings(for: kind) }
                        .controlSize(.small)
                } else {
                    Button("Allow…") { permissions.request(kind) }
                        .buttonStyle(.glassProminent)
                        .controlSize(.small)
                }
            }
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: Theme.cardCornerRadius, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        }
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cardCornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07))
        }
    }
}

extension PermissionKind {
    var title: LocalizedStringKey {
        switch self {
        case .accessibility: "Accessibility"
        case .screenRecording: "Screen Recording"
        }
    }

    var explanation: LocalizedStringKey {
        switch self {
        case .accessibility:
            "Lets BarBarMan see which app each menu bar item belongs to, rearrange items, and open them for you with a genuine click."
        case .screenRecording:
            "Lets BarBarMan read item names and show each item’s live appearance in the panel. Without it, app icons are shown instead."
        }
    }

    var symbol: String {
        switch self {
        case .accessibility: "accessibility"
        case .screenRecording: "rectangle.dashed.badge.record"
        }
    }

    var color: Color {
        switch self {
        case .accessibility: .blue
        case .screenRecording: .purple
        }
    }
}
