//
//  AppearanceSettingsView.swift
//  BarBarMan
//

import SwiftUI

struct AppearanceSettingsView: View {
    let environment: AppEnvironment

    var body: some View {
        @Bindable var settings = environment.settings

        Form {
            Section("Panel Style") {
                HStack(spacing: 12) {
                    ForEach(PanelStyle.allCases) { style in
                        PanelStyleCard(style: style, isSelected: settings.panelStyle == style) {
                            withAnimation(Theme.springSnappy) { settings.panelStyle = style }
                        }
                    }
                }
                .padding(.vertical, 6)
            }

            Section {
                Picker(selection: $settings.iconMode) {
                    Text("Live appearance").tag(IconMode.live)
                    Text("App icons").tag(IconMode.appIcon)
                } label: {
                    Text("Show items as")
                    Text("Live appearance mirrors exactly what the item draws in the menu bar.")
                }
                .pickerStyle(.radioGroup)

                Toggle(isOn: $settings.showLabels) {
                    Text("Show names under icons")
                    Text("Applies to the grid style.")
                }

                Toggle(isOn: $settings.liveRefresh) {
                    Text("Keep icons live while the panel is open")
                    Text("Refreshes every few seconds so clocks and meters stay current.")
                }
                .disabled(settings.iconMode != .live)
            } header: {
                Text("Icons")
            } footer: {
                Label("While BarBarMan captures icons, macOS briefly shows its purple screen-recording indicator. Only menu bar items are captured — never the rest of your screen.", systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
    }
}

private struct PanelStyleCard: View {
    let style: PanelStyle
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                preview
                    .frame(width: 150, height: 92)
                    .background {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(LinearGradient(colors: [Color(red: 0.36, green: 0.42, blue: 0.95), Color(red: 0.62, green: 0.38, blue: 0.92)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(hovering ? 0.2 : 0.08), lineWidth: isSelected ? 2.5 : 1)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                HStack(spacing: 5) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    Text(style.title)
                        .font(.callout.weight(isSelected ? .semibold : .regular))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    @ViewBuilder
    private var preview: some View {
        VStack(spacing: 0) {
            // Mini menu bar.
            HStack(spacing: 4) {
                Spacer()
                ForEach(0 ..< 3, id: \.self) { _ in
                    Circle().fill(.white.opacity(0.9)).frame(width: 4, height: 4)
                }
                RoundedRectangle(cornerRadius: 1.5).fill(.white).frame(width: 12, height: 6)
            }
            .padding(.horizontal, 8)
            .frame(height: 12)
            .background(.black.opacity(0.18))

            switch style {
            case .grid:
                miniPanel(width: 74, height: 56) {
                    VStack(spacing: 4) {
                        Capsule().fill(.white.opacity(0.5)).frame(height: 6)
                        ForEach(0 ..< 2, id: \.self) { _ in
                            HStack(spacing: 4) {
                                ForEach(0 ..< 4, id: \.self) { _ in
                                    RoundedRectangle(cornerRadius: 2.5).fill(.white.opacity(0.85)).frame(width: 11, height: 11)
                                }
                            }
                        }
                    }
                }
            case .list:
                miniPanel(width: 64, height: 62) {
                    VStack(alignment: .leading, spacing: 4) {
                        Capsule().fill(.white.opacity(0.5)).frame(height: 6)
                        ForEach(0 ..< 4, id: \.self) { index in
                            HStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 2).fill(.white.opacity(0.9)).frame(width: 8, height: 8)
                                Capsule().fill(.white.opacity(0.55)).frame(width: CGFloat(22 + (index % 2) * 10), height: 4)
                            }
                        }
                    }
                }
            case .bar:
                HStack(spacing: 5) {
                    ForEach(0 ..< 7, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 2).fill(.white.opacity(0.9)).frame(width: 9, height: 9)
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: 16)
                .background(.white.opacity(0.28), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .padding(.top, 3)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 6)
            }
            Spacer(minLength: 0)
        }
    }

    private func miniPanel<Content: View>(width: CGFloat, height: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(6)
            .frame(width: width, height: height, alignment: .top)
            .background(.white.opacity(0.28), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 0.5))
            .padding(.top, 4)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 8)
    }
}

extension PanelStyle {
    var title: LocalizedStringKey {
        switch self {
        case .grid: "Grid"
        case .list: "List"
        case .bar: "Bar"
        }
    }
}
