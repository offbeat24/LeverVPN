import AppKit
import SwiftUI

// 사용법: icon <iconset 폴더>. 앱 아이콘을 크기별로 그린다.
MainActor.assumeIsolated {
    for (pt, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
        let r = ImageRenderer(content: AppIcon(size: CGFloat(pt * scale))); r.scale = 1
        guard let c = r.cgImage, let d = NSBitmapImageRep(cgImage: c).representation(using: .png, properties: [:]) else { exit(1) }
        try! d.write(to: URL(fileURLWithPath: CommandLine.arguments[1] + "/icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png"))
    }
}
