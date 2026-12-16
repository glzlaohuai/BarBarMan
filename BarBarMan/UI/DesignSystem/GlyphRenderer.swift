//
//  GlyphRenderer.swift
//  BarBarMan
//

import AppKit

/// Draws BarBarMan's menu bar glyphs as resolution-independent template images.
enum GlyphRenderer {
    static func image(for glyph: MenuBarGlyph, pointSize: CGFloat = 18) -> NSImage {
        let size = NSSize(width: pointSize, height: pointSize)
        let image = NSImage(size: size, flipped: false) { rect in
            let scale = rect.width / 18
            let transform = NSAffineTransform()
            transform.scale(by: scale)
            transform.concat()
            NSColor.black.setFill()
            NSColor.black.setStroke()
            draw(glyph)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "BarBarMan"
        return image
    }

    private static func draw(_ glyph: MenuBarGlyph) {
        switch glyph {
        case .capsule:
            // A tiny menu bar holding three items.
            let body = NSBezierPath(roundedRect: NSRect(x: 1.25, y: 4.0, width: 15.5, height: 10.0), xRadius: 5.0, yRadius: 5.0)
            body.lineWidth = 1.5
            body.stroke()
            for x in [5.6, 9.0, 12.4] {
                NSBezierPath(ovalIn: NSRect(x: x - 1.35, y: 9.0 - 1.35, width: 2.7, height: 2.7)).fill()
            }

        case .grid:
            // Four collected items.
            let diameter: CGFloat = 5.6
            for (x, y) in [(3.0, 9.6), (9.4, 9.6), (3.0, 3.2), (9.4, 3.2)] {
                NSBezierPath(roundedRect: NSRect(x: x, y: y, width: diameter, height: diameter), xRadius: 1.9, yRadius: 1.9).fill()
            }

        case .stack:
            // "Bar, bar": two stacked bars, the lower one folding into a dot.
            NSBezierPath(roundedRect: NSRect(x: 1.5, y: 10.0, width: 15.0, height: 3.6), xRadius: 1.8, yRadius: 1.8).fill()
            NSBezierPath(roundedRect: NSRect(x: 1.5, y: 4.4, width: 9.2, height: 3.6), xRadius: 1.8, yRadius: 1.8).fill()
            NSBezierPath(ovalIn: NSRect(x: 12.6, y: 4.4, width: 3.6, height: 3.6)).fill()

        case .chevron:
            let path = NSBezierPath()
            path.move(to: NSPoint(x: 4.0, y: 11.0))
            path.line(to: NSPoint(x: 9.0, y: 6.0))
            path.line(to: NSPoint(x: 14.0, y: 11.0))
            path.lineWidth = 2.0
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.stroke()
        }
    }

    /// A slim divider shown in place of the separator while collapsing is paused.
    static func divider() -> NSImage {
        let image = NSImage(size: NSSize(width: 6, height: 18), flipped: false) { _ in
            NSColor.black.withAlphaComponent(0.55).setFill()
            NSBezierPath(roundedRect: NSRect(x: 2.25, y: 3, width: 1.5, height: 12), xRadius: 0.75, yRadius: 0.75).fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}
