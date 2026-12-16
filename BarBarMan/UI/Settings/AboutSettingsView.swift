//
//  AboutSettingsView.swift
//  BarBarMan
//

import AppKit
import SwiftUI

struct AboutSettingsView: View {
    let environment: AppEnvironment

    private var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        let menuBar = environment.menuBar

        VStack(spacing: 18) {
            Spacer(minLength: 10)
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 128, height: 128)
                .shadow(color: .black.opacity(0.18), radius: 16, y: 8)

            VStack(spacing: 6) {
                Text("BarBarMan")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                Text("Version \(version)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text("One panel for your whole menu bar.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
            }

            HStack(spacing: 12) {
                StatTile(value: menuBar.menuBarItems.count, label: "In Menu Bar", symbol: "menubar.rectangle", color: .blue)
                StatTile(value: menuBar.panelItems.count, label: "In Panel", symbol: "square.grid.2x2.fill", color: .indigo)
                StatTile(value: environment.rulesStore.rules.filter(\.isEnabled).count, label: "Smart Rules", symbol: "wand.and.stars", color: .purple)
            }
            .padding(.top, 6)

            HStack(spacing: 10) {
                Button {
                    NSWorkspace.shared.open(SupportLinks.repositoryURL)
                } label: {
                    Label {
                        Text(verbatim: "GitHub")
                    } icon: {
                        Image(systemName: "chevron.left.forwardslash.chevron.right")
                    }
                }
                Button {
                    environment.settingsWindow.navigation.selection = .support
                } label: {
                    Label("Support & Feedback", systemImage: "heart.fill")
                }
            }
            .buttonStyle(.glass)
            .padding(.top, 2)

            Spacer()

            Text("Made for crowded menu bars and notched displays.")
                .font(.footnote)
                .foregroundStyle(.tertiary)
                .padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
    }
}

private struct StatTile: View {
    let value: Int
    let label: LocalizedStringKey
    let symbol: String
    let color: Color

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(color)
            Text("\(value)")
                .font(.system(size: 24, weight: .semibold, design: .rounded).monospacedDigit())
                .contentTransition(.numericText())
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(width: 120, height: 104)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: Theme.cardCornerRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardCornerRadius, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
    }
}
