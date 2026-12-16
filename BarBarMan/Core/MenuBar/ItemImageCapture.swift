//
//  ItemImageCapture.swift
//  BarBarMan
//

import AppKit
import CoreGraphics

/// A processed snapshot of a menu bar item, ready to draw in the panel.
nonisolated struct CapturedIcon: @unchecked Sendable {
    /// Trimmed to the visible content.
    let image: CGImage
    /// `true` when the icon is monochrome, so the UI can tint it to match its background.
    let isTemplate: Bool
    /// Natural size in points.
    let pointSize: CGSize
}

nonisolated enum ItemImageCapture {
    /// Captures a set of status item windows. Windows that sit next to each other are grabbed
    /// in a single call and cropped afterwards, which is much cheaper than one call per item.
    static func capture(_ windows: [(id: CGWindowID, frame: CGRect)]) -> [CGWindowID: CapturedIcon] {
        guard let createImage = PrivateAPI.windowListCreateImageFromArray, !windows.isEmpty else { return [:] }

        // Group neighbouring windows; keep each group well below the WindowServer's
        // 16,384 px capture limit.
        let maxGroupWidth: CGFloat = 1600
        var groups: [[(id: CGWindowID, frame: CGRect)]] = []
        for window in windows.sorted(by: { $0.frame.minX < $1.frame.minX }) {
            guard window.frame.width > 0, window.frame.width < 800 else { continue }
            if let first = groups.last?.first,
               window.frame.maxX - first.frame.minX <= maxGroupWidth,
               abs(window.frame.minY - first.frame.minY) < 1 {
                groups[groups.count - 1].append(window)
            } else {
                groups.append([window])
            }
        }

        let options = CGWindowImageOption([.boundsIgnoreFraming, .bestResolution]).rawValue
        var result: [CGWindowID: CapturedIcon] = [:]
        for group in groups {
            let union = group.reduce(CGRect.null) { $0.union($1.frame) }
            var pointers: [UnsafeRawPointer?] = group.map { UnsafeRawPointer(bitPattern: UInt($0.id)) }
            guard let array = CFArrayCreate(nil, &pointers, pointers.count, nil),
                  let image = createImage(union, array, options)?.takeRetainedValue()
            else { continue }

            let scale = CGFloat(image.width) / union.width
            for window in group {
                let crop = CGRect(
                    x: (window.frame.minX - union.minX) * scale,
                    y: (window.frame.minY - union.minY) * scale,
                    width: window.frame.width * scale,
                    height: window.frame.height * scale
                ).integral
                guard let piece = image.cropping(to: crop),
                      let icon = IconAnalyzer.process(piece, scale: scale)
                else { continue }
                result[window.id] = icon
            }
        }
        return result
    }
}

nonisolated enum IconAnalyzer {
    /// Trims transparent margins and decides whether the icon is monochrome.
    static func process(_ image: CGImage, scale: CGFloat) -> CapturedIcon? {
        let width = image.width, height = image.height
        guard width > 0, height > 0, scale > 0,
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }

        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4, space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }

        var minX = width, maxX = -1, minY = height, maxY = -1
        var opaque = 0, colorful = 0
        for y in 0 ..< height {
            for x in 0 ..< width {
                let index = (y * width + x) * 4
                let alpha = Int(pixels[index + 3])
                guard alpha > 20 else { continue }
                opaque += 1
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
                let red = Double(pixels[index]) / Double(alpha)
                let green = Double(pixels[index + 1]) / Double(alpha)
                let blue = Double(pixels[index + 2]) / Double(alpha)
                if max(red, green, blue) - min(red, green, blue) > 0.2 {
                    colorful += 1
                }
            }
        }
        guard opaque > 4, maxX >= minX, maxY >= minY else { return nil }

        let padding = 1
        let crop = CGRect(
            x: max(0, minX - padding),
            y: max(0, minY - padding),
            width: min(width, maxX + padding + 1) - max(0, minX - padding),
            height: min(height, maxY + padding + 1) - max(0, minY - padding)
        )
        guard let trimmed = image.cropping(to: crop) else { return nil }

        let isTemplate = Double(colorful) / Double(opaque) < 0.03
        return CapturedIcon(
            image: trimmed,
            isTemplate: isTemplate,
            pointSize: CGSize(width: crop.width / scale, height: crop.height / scale)
        )
    }
}
