import AppKit
import SwiftUI

// 위젯과 아이콘을 창 없이 그림 파일로만 그린다.
let now = Date(), token = String(repeating: "ab", count: 32)
func state(_ p: Phase, problem: Bool = false, configured: Bool = true, age: TimeInterval = 0) -> WidgetState {
    .init(phase: p, hasProblem: problem, configured: configured, connectedAt: p == .connected ? now : nil, updatedAt: now.addingTimeInterval(-age), token: token)
}
let all = [state(.connected), state(.connecting), state(.disconnected), state(.disconnected, problem: true), state(.connected, age: 999), state(.disconnected, configured: false)]
func row(mono: Bool, dark: Bool = false) -> some View {
    HStack(spacing: 14) {
        ForEach(all.indices, id: \.self) { i in
            let e = StatusEntry(date: now, state: all[i], display: all[i].display(now: now))
            StatusView(entry: e, forceMonochrome: mono).frame(width: 164, height: 164)
                .background { if mono { Color.gray.opacity(0.35) } else { PlateBackground(on: [0, 1].contains(i)) } }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .containerShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }.padding(14).background(dark ? Color(white: 0.15) : Color(white: 0.75)).environment(\.colorScheme, dark ? .dark : .light)
}
@MainActor func write(_ v: some View, _ name: String, scale: CGFloat) {
    let r = ImageRenderer(content: v); r.scale = scale
    guard let c = r.cgImage, let d = NSBitmapImageRep(cgImage: c).representation(using: .png, properties: [:]) else { exit(1) }
    try! d.write(to: URL(fileURLWithPath: CommandLine.arguments[1] + "/" + name))
}
MainActor.assumeIsolated {
    write(VStack(spacing: 0) { row(mono: false); row(mono: true); row(mono: true, dark: true) }, "widget.png", scale: 2)
    // 작은 아이콘은 실제 픽셀을 그대로 키워 본다
    write(HStack(spacing: 20) {
        AppIcon(size: 1024).frame(width: 1024, height: 1024).scaleEffect(0.5).frame(width: 512, height: 512)
        ForEach([64, 32, 16], id: \.self) { n in
            let r = ImageRenderer(content: AppIcon(size: CGFloat(n)))
            Image(decorative: r.cgImage!, scale: 1).interpolation(.none).resizable().frame(width: 256, height: 256)
        }
    }.padding(10).background(Color(white: 0.85)), "icons.png", scale: 1)
}
