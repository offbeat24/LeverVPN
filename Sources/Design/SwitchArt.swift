import SwiftUI

/// 세월에 바랜 아이보리 판과 하얀 토글 스위치. 사진 없이 도형으로만 그린다.
enum LeverPosition: Equatable { case up, middle, down }

extension Color {
    init(hex: UInt32, _ opacity: Double = 1) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, opacity: opacity)
    }
}

enum SwitchArt {
    static let rim = Color(hex: 0xfbf1d4), text = Color(hex: 0x4a3c1e), subtext = Color(hex: 0x67552e)

    private static func linear(_ stops: [(UInt32, Double)], _ a: CGPoint, _ b: CGPoint) -> GraphicsContext.Shading {
        .linearGradient(Gradient(stops: stops.map { .init(color: Color(hex: $0.0), location: $0.1) }), startPoint: a, endPoint: b)
    }
    private static func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat = 0) -> Path {
        Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r, style: r > 40 ? .continuous : .circular)
    }

    /// 판 바탕과 세월에 얼룩진 변색
    static func plate(_ c: GraphicsContext, _ r: CGRect, _ shape: Path, on: Bool) {
        c.fill(shape, with: linear(on ? [(0xf9eecf, 0), (0xe7dbbb, 1)] : [(0xdbcfb0, 0), (0xc8bc9e, 1)],
                                   r.origin, CGPoint(x: r.maxX, y: r.maxY)))
        let stain = Gradient(stops: [.init(color: Color(hex: 0x8a5a14, 0), location: 0.45), .init(color: Color(hex: 0x8a5a14, 0.22), location: 1)])
        c.fill(shape, with: .radialGradient(stain, center: CGPoint(x: r.minX + r.width * 0.42, y: r.minY + r.height * 0.4), startRadius: 0, endRadius: r.width * 0.78))
    }

    static func screw(_ base: GraphicsContext, _ p: CGPoint, _ r: CGFloat, degrees: Double) {
        var c = base; c.translateBy(x: p.x, y: p.y)
        let circle = Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
        let g = Gradient(stops: [.init(color: Color(hex: 0xf7eccd), location: 0), .init(color: Color(hex: 0xd6caac), location: 0.6), .init(color: Color(hex: 0xa69c81), location: 1)])
        c.fill(circle, with: .radialGradient(g, center: CGPoint(x: -r * 0.3, y: -r * 0.3), startRadius: 0, endRadius: r * 1.4))
        c.stroke(circle, with: .color(Color(hex: 0xa79c80)), lineWidth: r * 0.08)
        c.rotate(by: .degrees(degrees)); c.clip(to: circle)
        c.fill(rect(-r * 0.93, -r * 0.13, r * 1.86, r * 0.26), with: .color(Color(hex: 0x7d735d)))
    }

    /// 위로 올라간 레버의 외곽. 내려간 레버는 위아래를 뒤집는다.
    private static func leverPath(_ s: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: -46, y: 22 * s)); p.addLine(to: CGPoint(x: -56, y: -132 * s))
        p.addQuadCurve(to: CGPoint(x: -36, y: -152 * s), control: CGPoint(x: -56, y: -152 * s))
        p.addLine(to: CGPoint(x: 36, y: -152 * s))
        p.addQuadCurve(to: CGPoint(x: 56, y: -132 * s), control: CGPoint(x: 56, y: -152 * s))
        p.addLine(to: CGPoint(x: 46, y: 22 * s)); p.closeSubpath()
        return p
    }
    private static func quad(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: -a.0, y: a.1)); p.addLine(to: CGPoint(x: -b.0, y: b.1))
        p.addLine(to: CGPoint(x: b.0, y: b.1)); p.addLine(to: CGPoint(x: a.0, y: a.1)); p.closeSubpath()
        return p
    }

    static func toggle(_ base: GraphicsContext, at p: CGPoint, scale: CGFloat, _ position: LeverPosition, label: Bool = true) {
        var c = base; c.translateBy(x: p.x, y: p.y); c.scaleBy(x: scale, y: scale)
        c.fill(rect(-66, -131, 132, 262, 7), with: .color(.white))
        c.fill(rect(-62, -127, 124, 254, 5), with: .color(Color(hex: 0xa39d91)))
        c.fill(rect(-54, -119, 108, 238, 3), with: .color(Color(hex: 0xded9ce)))
        let slope: (CGRect, [(UInt32, Double)]) = switch position {
        case .up: (CGRect(x: -46, y: -20, width: 92, height: 132), [(0xcfcabe, 0), (0xe9e5dc, 1)])
        case .down: (CGRect(x: -46, y: -112, width: 92, height: 132), [(0xf5f2ea, 0), (0xe2ddd2, 1)])
        case .middle: (CGRect(x: -46, y: -112, width: 92, height: 224), [(0xe9e5dc, 0), (0xcfcabe, 1)])
        }
        c.fill(Path(slope.0), with: linear(slope.1, CGPoint(x: 0, y: slope.0.minY), CGPoint(x: 0, y: slope.0.maxY)))
        if label, position != .middle {
            c.draw(Text(position == .up ? "ON" : "OFF").font(.custom("Helvetica-Bold", fixedSize: 30)).foregroundColor(Color(hex: 0x8f897c)),
                   at: CGPoint(x: 0, y: position == .up ? 88 - 11 : -66 - 11))
        }
        let lever = position == .middle ? rect(-55, -58, 110, 112, 16) : leverPath(position == .up ? 1 : -1)
        // 그림자는 좌표 배율을 따르지 않으므로 직접 맞춘다
        var shadow = c; shadow.addFilter(.shadow(color: Color(hex: 0x5a4e35, 0.5), radius: 14 * scale, x: 8 * scale, y: 26 * scale))
        shadow.fill(lever, with: .color(Color(hex: 0xf4f1ea)))
        c.fill(lever, with: linear([(0xfffefb, 0), (0xf4f1ea, 0.75), (0xdcd7cc, 1)], CGPoint(x: -56, y: 0), CGPoint(x: 56, y: 0)))
        switch position {
        case .up:
            c.fill(quad((46, 22), (49, -14)), with: .color(Color(hex: 0xb9b3a6)))
            c.fill(rect(-50, -149.5, 100, 7, 3.5), with: .color(.white))
        case .down:
            c.fill(quad((46, -22), (49, 10)), with: .color(Color(hex: 0xfffefa)))
            var tip = c; tip.clip(to: lever); tip.fill(Path(CGRect(x: -60, y: 118, width: 120, height: 40)), with: .color(Color(hex: 0xcdc7ba)))
        case .middle: break
        }
        c.stroke(lever, with: .color(Color(hex: 0xc9c3b6)), lineWidth: 2)
    }

    /// macOS가 위젯을 단색으로 바꿀 때 쓰는 그림. 색 없이 레버 위치만으로 구분된다.
    static func monochromeToggle(_ base: GraphicsContext, at p: CGPoint, scale: CGFloat, _ position: LeverPosition) {
        var c = base; c.translateBy(x: p.x, y: p.y); c.scaleBy(x: scale, y: scale)
        c.stroke(rect(-64, -129, 128, 258, 12), with: .color(.primary.opacity(0.7)), lineWidth: 9)
        let y: CGFloat = switch position { case .up: -112; case .middle: -52; case .down: 8 }
        c.fill(rect(-44, y, 88, 104, 14), with: .color(.primary))
    }
}

/// 앱 아이콘. macOS 규격대로 1024 캔버스 안의 824 둥근 사각형에 그린다.
struct AppIcon: View {
    let size: CGFloat
    var body: some View {
        Canvas { base, _ in
            var c = base; let s = size / 1024; c.scaleBy(x: s, y: s)
            let r = CGRect(x: 100, y: 100, width: 824, height: 824)
            func edge(_ inset: CGFloat) -> Path { Path(roundedRect: r.insetBy(dx: inset, dy: inset), cornerRadius: 185 - inset, style: .continuous) }
            var shadow = c; shadow.addFilter(.shadow(color: .black.opacity(0.28), radius: 12 * s, x: 0, y: 10 * s))
            shadow.fill(edge(0), with: .color(Color(hex: 0xe7dbbb)))
            SwitchArt.plate(c, r, edge(0), on: true)
            c.stroke(edge(7), with: .color(SwitchArt.rim), lineWidth: 14)
            c.stroke(edge(16.5), with: .color(Color(hex: 0xd0c3a2)), lineWidth: 5)
            // 아주 작은 크기에서는 레버만 크게 그려 알아보기 쉽게 한다
            if size <= 32 { SwitchArt.toggle(c, at: CGPoint(x: 512, y: 512), scale: 2.35, .up, label: false); return }
            SwitchArt.screw(c, CGPoint(x: 512, y: 205), 38, degrees: -38)
            SwitchArt.screw(c, CGPoint(x: 512, y: 819), 38, degrees: 24)
            SwitchArt.toggle(c, at: CGPoint(x: 512, y: 512), scale: 1.62, .up)
        }
        .frame(width: size, height: size)
    }
}
