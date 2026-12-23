import AppKit

/// 메뉴바용 단색 스위치. 템플릿 이미지라 밝은 메뉴바와 어두운 메뉴바에 맞춰 색이 바뀐다.
enum MenuBarIcon {
    enum Kind: Equatable { case lever(LeverPosition), alert }

    static func image(_ kind: Kind, description: String) -> NSImage {
        // 18x18pt, y는 아래로 증가
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, inset i: CGFloat = 0) -> NSBezierPath {
                NSBezierPath(roundedRect: NSRect(x: x + i, y: y + i, width: w - 2 * i, height: h - 2 * i), xRadius: r - i, yRadius: r - i)
            }
            func stroke(_ p: NSBezierPath, _ w: CGFloat) { p.lineWidth = w; p.stroke() }
            func outlinedPlate() { stroke(box(3.5, 1, 11, 16, 2.3, inset: 0.65), 1.3) }
            NSColor.black.set()
            switch kind {
            case .lever(let position):
                if position == .up {
                    box(3.5, 1, 11, 16, 2.3).fill()
                    NSGraphicsContext.current?.compositingOperation = .destinationOut
                    box(6.5, 4.2, 5, 9.6, 0.7).fill()
                    NSGraphicsContext.current?.compositingOperation = .sourceOver
                } else {
                    outlinedPlate()
                    stroke(box(6.5, 4.2, 5, 9.6, 0.7, inset: 0.45), 0.9)
                }
                let y: CGFloat = switch position { case .up: 4.9; case .middle: 7.1; case .down: 9.3 }
                box(7.2, y, 3.6, 4, 0.5).fill()
            case .alert:
                outlinedPlate()
                box(8.1, 4.6, 1.8, 5.6, 0.9).fill()
                NSBezierPath(ovalIn: NSRect(x: 7.9, y: 11.5, width: 2.2, height: 2.2)).fill()
            }
            return true
        }
        img.isTemplate = true; img.accessibilityDescription = description
        return img
    }
}
