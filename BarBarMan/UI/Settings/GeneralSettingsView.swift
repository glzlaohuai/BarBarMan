//
//  GeneralSettingsView.swift
//  BarBarMan
//

import AppKit
import SwiftUI

struct GeneralSettingsView: View {
    let environment: AppEnvironment

    var body: some View {
        @Bindable var settings = environment.settings
        let loginItem = environment.loginItem
        let menuBar = environment.menuBar

        Form {
            Section {
                Toggle(isOn: Binding(get: { loginItem.isEnabled }, set: { loginItem.setEnabled($0) })) {
                    Text("Launch BarBarMan at login")
                    Text("Keep your menu bar tidy from the moment you sign in.")
                }
                if loginItem.requiresApproval {
                    HStack {
                        Label("Waiting for approval in System Settings", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("Open Login Items…") { loginItem.openLoginItemsSettings() }
                    }
                    .font(.callout)
                }
            }

            Section("Behavior") {
                Picker(selection: $settings.newItemPolicy) {
                    Text("Tuck into the panel").tag(NewItemPolicy.panel)
                    Text("Show in the menu bar").tag(NewItemPolicy.menuBar)
                } label: {
                    Text("When a new item appears")
                    Text("New items get a dot in the panel until you’ve seen them.")
                }

                Toggle(isOn: $settings.restoreAfterUse) {
                    Text("Tuck items away again after use")
                    Text("An item opened from the panel returns once its menu closes.")
                }

                Toggle(isOn: Binding(get: { menuBar.isPaused }, set: { menuBar.setPaused($0) })) {
                    Text("Show all items in the menu bar")
                    Text("Temporarily pauses collapsing, e.g. to ⌘-drag items by hand.")
                }
            }

            Section("Menu Bar Icon") {
                GlyphPicker(selection: $settings.glyph)
                    .padding(.vertical, 4)
            }

            Section {
                HStack {
                    Button("Show Welcome Guide…") { environment.showOnboarding() }
                    Spacer()
                    Button("Quit BarBarMan", role: .destructive) { AppTermination.quit() }
                }
            } footer: {
                Text("Quitting BarBarMan puts every item back in the menu bar.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
    }
}

private struct GlyphPicker: View {
    @Binding var selection: MenuBarGlyph

    var body: some View {
        HStack(spacing: 10) {
            ForEach(MenuBarGlyph.allCases) { glyph in
                let selected = glyph == selection
                Button {
                    withAnimation(Theme.springSnappy) { selection = glyph }
                } label: {
                    VStack(spacing: 6) {
                        Image(nsImage: GlyphRenderer.image(for: glyph, pointSize: 22))
                            .renderingMode(.template)
                            .foregroundStyle(selected ? Color.white : Color.primary)
                            .frame(width: 64, height: 40)
                            .background {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(selected ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(Color.primary.opacity(0.06)))
                            }
                            .overlay {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(selected ? 0 : 0.08))
                            }
                        Text(glyph.title)
                            .font(.caption)
                            .foregroundStyle(selected ? .primary : .secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }
}

extension MenuBarGlyph {
    var title: LocalizedStringKey {
        switch self {
        case .capsule: "Capsule"
        case .grid: "Grid"
        case .stack: "Bars"
        case .chevron: "Chevron"
        }
    }
}
