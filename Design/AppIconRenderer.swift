import SwiftUI
import AppKit

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

struct Glyph: Shape {
    // The capsule-with-three-dots glyph, drawn in an 18x18 design space.
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 18
        var p = Path()
        p.addRoundedRect(in: CGRect(x: 1.25 * s, y: 4 * s, width: 15.5 * s, height: 10 * s), cornerSize: CGSize(width: 5 * s, height: 5 * s), style: .continuous)
        return p
    }
}

struct PopoverShape: Shape {
    var caretX: CGFloat          // 0...1 across the width
    var caretHeight: CGFloat = 36
    var caretWidth: CGFloat = 76
    var radius: CGFloat = 72
    func path(in rect: CGRect) -> Path {
        let body = CGRect(x: rect.minX, y: rect.minY + caretHeight, width: rect.width, height: rect.height - caretHeight)
        let cx = rect.minX + rect.width * caretX
        var p = Path()
        p.move(to: CGPoint(x: body.minX + radius, y: body.minY))
        p.addLine(to: CGPoint(x: cx - caretWidth / 2, y: body.minY))
        p.addCurve(to: CGPoint(x: cx, y: rect.minY), control1: CGPoint(x: cx - caretWidth / 4, y: body.minY), control2: CGPoint(x: cx - 10, y: rect.minY))
        p.addCurve(to: CGPoint(x: cx + caretWidth / 2, y: body.minY), control1: CGPoint(x: cx + 10, y: rect.minY), control2: CGPoint(x: cx + caretWidth / 4, y: body.minY))
        p.addLine(to: CGPoint(x: body.maxX - radius, y: body.minY))
        p.addArc(tangent1End: CGPoint(x: body.maxX, y: body.minY), tangent2End: CGPoint(x: body.maxX, y: body.minY + radius), radius: radius)
        p.addLine(to: CGPoint(x: body.maxX, y: body.maxY - radius))
        p.addArc(tangent1End: CGPoint(x: body.maxX, y: body.maxY), tangent2End: CGPoint(x: body.maxX - radius, y: body.maxY), radius: radius)
        p.addLine(to: CGPoint(x: body.minX + radius, y: body.maxY))
        p.addArc(tangent1End: CGPoint(x: body.minX, y: body.maxY), tangent2End: CGPoint(x: body.minX, y: body.maxY - radius), radius: radius)
        p.addLine(to: CGPoint(x: body.minX, y: body.minY + radius))
        p.addArc(tangent1End: CGPoint(x: body.minX, y: body.minY), tangent2End: CGPoint(x: body.minX + radius, y: body.minY), radius: radius)
        p.closeSubpath()
        return p
    }
}

struct Caret: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.midX - 8, y: rect.minY + 6), control: CGPoint(x: rect.midX - 18, y: rect.maxY - 4))
        p.addQuadCurve(to: CGPoint(x: rect.midX + 8, y: rect.minY + 6), control: CGPoint(x: rect.midX, y: rect.minY - 4))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY), control: CGPoint(x: rect.midX + 18, y: rect.maxY - 4))
        return p
    }
}

struct Tile: View {
    let top: UInt32
    let bottom: UInt32
    var body: some View {
        RoundedRectangle(cornerRadius: 30, style: .continuous)
            .fill(LinearGradient(colors: [Color(hex: top), Color(hex: bottom)], startPoint: .top, endPoint: .bottom))
            .overlay(
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(LinearGradient(colors: [.white.opacity(0.45), .clear], startPoint: .top, endPoint: .center))
                    .padding(3)
                    .mask(RoundedRectangle(cornerRadius: 30, style: .continuous))
            )
            .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 2))
            .frame(width: 112, height: 112)
            .shadow(color: Color(hex: bottom).opacity(0.45), radius: 10, y: 6)
    }
}

struct AppIcon: View {
    var body: some View {
        ZStack {
            // Body
            RoundedRectangle(cornerRadius: 186, style: .continuous)
                .fill(LinearGradient(stops: [
                    .init(color: Color(hex: 0x4F5BFF), location: 0),
                    .init(color: Color(hex: 0x6E44F6), location: 0.5),
                    .init(color: Color(hex: 0xA445E8), location: 1),
                ], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(
                    RadialGradient(colors: [.white.opacity(0.32), .clear], center: UnitPoint(x: 0.25, y: 0.05), startRadius: 10, endRadius: 620)
                        .clipShape(RoundedRectangle(cornerRadius: 186, style: .continuous))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 186, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 5)
                )
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.28), radius: 24, y: 14)

            // Menu bar strip
            ZStack(alignment: .trailing) {
                RoundedRectangle(cornerRadius: 44, style: .continuous)
                    .fill(.white.opacity(0.16))
                    .overlay(RoundedRectangle(cornerRadius: 44, style: .continuous).strokeBorder(.white.opacity(0.38), lineWidth: 3))
                HStack(spacing: 26) {
                    Circle().fill(.white.opacity(0.55)).frame(width: 26, height: 26)
                    Circle().fill(.white.opacity(0.55)).frame(width: 26, height: 26)
                    // Highlighted BarBarMan glyph
                    ZStack {
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .fill(.white)
                            .frame(width: 128, height: 64)
                            .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
                        Glyph()
                            .stroke(Color(hex: 0x6248F5), style: StrokeStyle(lineWidth: 7.5))
                            .frame(width: 90, height: 90)
                        HStack(spacing: 13) {
                            ForEach(0..<3, id: \.self) { _ in Circle().fill(Color(hex: 0x6248F5)).frame(width: 13, height: 13) }
                        }
                    }
                    RoundedRectangle(cornerRadius: 7).fill(.white.opacity(0.75)).frame(width: 74, height: 22)
                }
                .padding(.trailing, 44)
            }
            .frame(width: 700, height: 100)
            .offset(y: -262)

            // Popover panel with a caret pointing at the glyph
            ZStack {
                PopoverShape(caretX: 0.5 + 142.0 / 560.0)
                    .fill(Color(hex: 0x2A1E9C).opacity(0.28))
                    .blur(radius: 28)
                    .offset(y: 20)
                PopoverShape(caretX: 0.5 + 142.0 / 560.0)
                    .fill(LinearGradient(colors: [.white.opacity(0.34), .white.opacity(0.16)], startPoint: .top, endPoint: .bottom))
                PopoverShape(caretX: 0.5 + 142.0 / 560.0)
                    .stroke(LinearGradient(colors: [.white.opacity(0.9), .white.opacity(0.25)], startPoint: .top, endPoint: .bottom), lineWidth: 4)

                VStack(spacing: 30) {
                    HStack(spacing: 30) {
                        Tile(top: 0xFFC24B, bottom: 0xFF8A00)
                        Tile(top: 0x5CF08A, bottom: 0x1FB955)
                        Tile(top: 0x5BB8FF, bottom: 0x1677FF)
                    }
                    HStack(spacing: 30) {
                        Tile(top: 0xFF7AA0, bottom: 0xFF2D6B)
                        Tile(top: 0x8BF0FF, bottom: 0x20B8E8)
                        Tile(top: 0xFFE36A, bottom: 0xF7B500)
                    }
                }
                .offset(y: 18)
            }
            .frame(width: 560, height: 456)
            .offset(x: 0, y: 112)
        }
        .frame(width: 1024, height: 1024)
    }
}

@MainActor func render() {
    let renderer = ImageRenderer(content: AppIcon())
    renderer.scale = 1
    renderer.isOpaque = false
    guard let cg = renderer.cgImage else { print("render failed"); exit(1) }
    let rep = NSBitmapImageRep(cgImage: cg)
    let data = rep.representation(using: .png, properties: [:])!
    try! data.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
    print("wrote", cg.width, cg.height)
}
MainActor.assumeIsolated { render() }
