//
//  ItemImageCache.swift
//  BarBarMan
//

import AppKit
import CryptoKit
import Observation

/// Remembers the latest snapshot of every item, in memory and on disk, so the panel can
/// render instantly — even right after launch — while a fresh capture runs in the background.
@MainActor
@Observable
final class ItemImageCache {
    struct Entry: Equatable {
        let image: NSImage
        let isTemplate: Bool
        let size: CGSize
        let capturedAt: Date
    }

    private(set) var entries: [ItemIdentifier: Entry] = [:]

    @ObservationIgnored private let directory: URL
    @ObservationIgnored private var pendingWrites: [ItemIdentifier: CapturedIcon] = [:]
    @ObservationIgnored private var writeTask: Task<Void, Never>?

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        directory = caches.appendingPathComponent(Log.subsystem, isDirectory: true)
            .appendingPathComponent("ItemIcons", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        loadFromDisk()
    }

    func entry(for identifier: ItemIdentifier) -> Entry? {
        entries[identifier]
    }

    func store(_ icons: [ItemIdentifier: CapturedIcon]) {
        guard !icons.isEmpty else { return }
        let now = Date()
        var updated = entries
        for (identifier, icon) in icons {
            let image = NSImage(cgImage: icon.image, size: icon.pointSize)
            image.isTemplate = icon.isTemplate
            updated[identifier] = Entry(image: image, isTemplate: icon.isTemplate, size: icon.pointSize, capturedAt: now)
            pendingWrites[identifier] = icon
        }
        entries = updated
        scheduleWrite()
    }

    func migrate(_ mapping: [ItemIdentifier: ItemIdentifier]) {
        guard !mapping.isEmpty else { return }
        var updated: [ItemIdentifier: Entry] = [:]
        for (identifier, entry) in entries {
            let target = mapping[identifier] ?? identifier
            if updated[target] == nil || mapping[identifier] != nil {
                updated[target] = entry
            }
        }
        entries = updated
    }

    // MARK: Disk

    nonisolated private struct Metadata: Codable {
        var identifier: String
        var isTemplate: Bool
        var width: Double
        var height: Double
    }

    private func fileStem(for identifier: ItemIdentifier) -> String {
        let digest = SHA256.hash(data: Data(identifier.rawValue.utf8))
        return digest.prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    private func scheduleWrite() {
        writeTask?.cancel()
        writeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.flushWrites()
        }
    }

    private func flushWrites() {
        let writes = pendingWrites
        pendingWrites.removeAll()
        let directory = directory
        let stems = writes.keys.reduce(into: [ItemIdentifier: String]()) { $0[$1] = fileStem(for: $1) }
        let payload = UncheckedBox(writes)
        Task.detached(priority: .utility) {
            for (identifier, icon) in payload.value {
                guard let stem = stems[identifier] else { continue }
                let rep = NSBitmapImageRep(cgImage: icon.image)
                guard let png = rep.representation(using: .png, properties: [:]) else { continue }
                let meta = Metadata(identifier: identifier.rawValue, isTemplate: icon.isTemplate,
                                    width: icon.pointSize.width, height: icon.pointSize.height)
                try? png.write(to: directory.appendingPathComponent("\(stem).png"), options: .atomic)
                if let json = try? JSONEncoder().encode(meta) {
                    try? json.write(to: directory.appendingPathComponent("\(stem).json"), options: .atomic)
                }
            }
        }
    }

    private func loadFromDisk() {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        var loaded: [ItemIdentifier: Entry] = [:]
        for jsonURL in files where jsonURL.pathExtension == "json" {
            guard let data = try? Data(contentsOf: jsonURL),
                  let meta = try? JSONDecoder().decode(Metadata.self, from: data),
                  let image = NSImage(contentsOf: jsonURL.deletingPathExtension().appendingPathExtension("png"))
            else { continue }
            let size = CGSize(width: meta.width, height: meta.height)
            image.size = size
            image.isTemplate = meta.isTemplate
            let modified = (try? jsonURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            loaded[ItemIdentifier(rawValue: meta.identifier)] = Entry(image: image, isTemplate: meta.isTemplate, size: size, capturedAt: modified)
        }
        entries = loaded
    }
}
