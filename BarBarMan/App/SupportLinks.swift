//
//  SupportLinks.swift
//  BarBarMan
//
//  Where "Sponsor" and "Send Feedback" lead. Sponsor channels without an account stay hidden
//  everywhere in the app, so filling one in here is all it takes to switch it on.
//
//  When an account changes, also update .github/FUNDING.yml and the README.
//

import AppKit

nonisolated enum SupportLinks {
    /// GitHub repository (`owner/name`). Bug reports and feature requests go to its issues.
    static let repository = "glzlaohuai/BarBarMan"

    /// github.com/sponsors/<account>
    static let githubSponsors: String? = "glzlaohuai"
    /// buymeacoffee.com/<account>
    static let buyMeACoffee: String? = nil
    /// afdian.com/a/<account> (爱发电)
    static let afdian: String? = nil

    // WeChat Pay / Alipay QR codes: add `sponsor-wechat.png` and `sponsor-alipay.png` (or .jpg)
    // to BarBarMan/Resources/Sponsor/ and rebuild — each one appears as soon as it exists.

    static var repositoryURL: URL {
        URL(string: "https://github.com/\(repository)")!
    }

    /// Whether there is at least one way to sponsor BarBarMan.
    static var canSponsor: Bool {
        !SponsorChannel.available.isEmpty || !PaymentQRCode.available.isEmpty
    }
}

// MARK: - Sponsoring

nonisolated enum SponsorChannel: String, CaseIterable, Identifiable, Sendable {
    case githubSponsors
    case buyMeACoffee
    case afdian

    var id: String { rawValue }

    var url: URL? {
        switch self {
        case .githubSponsors: SupportLinks.githubSponsors.flatMap { URL(string: "https://github.com/sponsors/\($0)") }
        case .buyMeACoffee: SupportLinks.buyMeACoffee.flatMap { URL(string: "https://buymeacoffee.com/\($0)") }
        case .afdian: SupportLinks.afdian.flatMap { URL(string: "https://afdian.com/a/\($0)") }
        }
    }

    /// Channels with an account, in display order.
    static var available: [SponsorChannel] {
        allCases.filter { $0.url != nil }
    }
}

nonisolated enum PaymentQRCode: String, CaseIterable, Identifiable, Sendable {
    case wechat
    case alipay

    var id: String { rawValue }

    var image: NSImage? {
        Bundle.main.image(forResource: "sponsor-\(rawValue)")
    }

    /// QR codes whose image is bundled with the app.
    static var available: [PaymentQRCode] {
        allCases.filter { Bundle.main.urlForImageResource("sponsor-\($0.rawValue)") != nil }
    }
}

// MARK: - Feedback

nonisolated enum FeedbackKind: String, Sendable {
    case bug
    case feature

    /// Issue form in .github/ISSUE_TEMPLATE. Its field ids match the query items below.
    private var template: String {
        switch self {
        case .bug: "bug_report.yml"
        case .feature: "feature_request.yml"
        }
    }

    /// A new GitHub issue using the matching issue form, with the version fields filled in.
    func issueURL(systemInfo: SystemInfo) -> URL {
        var fields = [
            ("template", template),
            ("version", systemInfo.appVersion),
            ("macos", systemInfo.macOSVersion),
        ]
        if self == .bug {
            fields.append(("system-info", systemInfo.report))
        }
        // Strict encoding: URLComponents would leave "&", "=" and "+" in values unescaped.
        let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        let query = fields
            .map { name, value in "\(name)=\(value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? "")" }
            .joined(separator: "&")
        return URL(string: "https://github.com/\(SupportLinks.repository)/issues/new?\(query)")!
    }
}
