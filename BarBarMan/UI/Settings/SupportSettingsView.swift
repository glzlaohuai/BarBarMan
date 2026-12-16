//
//  SupportSettingsView.swift
//  BarBarMan
//

import AppKit
import SwiftUI

struct SupportSettingsView: View {
    let environment: AppEnvironment
    @State private var showsSystemInfo = false
    @State private var didCopy = false

    var body: some View {
        let channels = SponsorChannel.available
        let qrCodes = PaymentQRCode.available
        let systemInfo = SystemInfo(environment: environment)

        Form {
            Section {
                SupportHero()
            }

            if !channels.isEmpty || !qrCodes.isEmpty {
                Section("Sponsor") {
                    ForEach(channels) { channel in
                        LinkRow(symbol: channel.symbol, color: channel.color, title: channel.title, detail: channel.detail) {
                            if let url = channel.url { NSWorkspace.shared.open(url) }
                        }
                    }
                    if !qrCodes.isEmpty {
                        QRCodesView(codes: qrCodes)
                    }
                }
            }

            Section("Other Ways to Help") {
                LinkRow(symbol: "star.fill", color: .orange,
                        title: Text("Star BarBarMan on GitHub"),
                        detail: Text("Stars help more people discover BarBarMan.")) {
                    NSWorkspace.shared.open(SupportLinks.repositoryURL)
                }
            }

            Section {
                LinkRow(symbol: "ladybug.fill", color: .red,
                        title: Text("Report a Bug"),
                        detail: Text("Something isn’t working as expected.")) {
                    environment.openFeedback(.bug)
                }
                LinkRow(symbol: "lightbulb.fill", color: .yellow,
                        title: Text("Request a Feature"),
                        detail: Text("Suggest a new feature or an improvement.")) {
                    environment.openFeedback(.feature)
                }
            } header: {
                Text("Feedback")
            } footer: {
                Text("Opens a new issue on GitHub with your BarBarMan and macOS versions already filled in. A free GitHub account is required.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section {
                DisclosureGroup(isExpanded: $showsSystemInfo) {
                    Text(systemInfo.report)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4)
                } label: {
                    HStack {
                        Text("System Information")
                        Spacer()
                        Button(didCopy ? "Copied" : "Copy") { copy(systemInfo.report) }
                            .controlSize(.small)
                    }
                }
            } footer: {
                Text("Included in bug reports so problems can be reproduced. It contains no personal information and no names of your apps or menu bar items.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        withAnimation { didCopy = true }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation { didCopy = false }
        }
    }
}

private struct SupportHero: View {
    @State private var beat = false

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: "heart.fill")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.white)
                .symbolEffect(.bounce, value: beat)
                .frame(width: 54, height: 54)
                .background(
                    LinearGradient(colors: [Color(red: 1.0, green: 0.45, blue: 0.58), Color(red: 0.92, green: 0.22, blue: 0.38)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                )
                .shadow(color: Color.pink.opacity(0.35), radius: 8, y: 3)

            VStack(alignment: .leading, spacing: 4) {
                Text("Enjoying BarBarMan?")
                    .font(.title3.weight(.semibold))
                Text("BarBarMan is free. If it keeps your menu bar tidy, consider supporting its development — it helps BarBarMan keep up with every new version of macOS.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 6)
        .task {
            try? await Task.sleep(for: .milliseconds(300))
            beat.toggle()
        }
    }
}

/// A form row that opens something outside the app.
private struct LinkRow: View {
    let symbol: String
    let color: Color
    let title: Text
    let detail: Text
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                SymbolBadge(symbol: symbol, color: color, size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    title
                    detail
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(hovering ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .pointerStyle(.link)
    }
}

private struct QRCodesView: View {
    let codes: [PaymentQRCode]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Scan with your phone to sponsor.", systemImage: "qrcode")
                .foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 28) {
                ForEach(codes) { code in
                    if let image = code.image {
                        VStack(spacing: 8) {
                            Image(nsImage: image)
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(contentMode: .fit)
                                .frame(maxWidth: 170, maxHeight: 170)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            Text(code.title)
                                .font(.callout.weight(.medium))
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 4)
    }
}

extension SponsorChannel {
    var title: Text {
        switch self {
        case .githubSponsors: Text(verbatim: "GitHub Sponsors")
        case .buyMeACoffee: Text(verbatim: "Buy Me a Coffee")
        case .afdian: Text("Afdian")
        }
    }

    var detail: Text {
        switch self {
        case .githubSponsors: Text("Monthly or one-time sponsorship through GitHub.")
        case .buyMeACoffee: Text("Buy a coffee with a card, Apple Pay or PayPal.")
        case .afdian: Text("Sponsor with WeChat Pay or Alipay.")
        }
    }

    var symbol: String {
        switch self {
        case .githubSponsors: "heart.fill"
        case .buyMeACoffee: "cup.and.saucer.fill"
        case .afdian: "bolt.heart.fill"
        }
    }

    var color: Color {
        switch self {
        case .githubSponsors: .pink
        case .buyMeACoffee: .orange
        case .afdian: .purple
        }
    }
}

extension PaymentQRCode {
    var title: LocalizedStringKey {
        switch self {
        case .wechat: "WeChat Pay"
        case .alipay: "Alipay"
        }
    }
}
