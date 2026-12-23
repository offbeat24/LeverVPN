import SwiftUI
import WidgetKit

struct StatusEntry: TimelineEntry { let date: Date; let state: WidgetState?; let display: WidgetState.Display }

struct StatusProvider: TimelineProvider {
    private func entry(_ s: WidgetState?, at d: Date) -> StatusEntry { .init(date: d, state: s, display: s?.display(now: d) ?? .setup) }

    func placeholder(in _: Context) -> StatusEntry { .init(date: .now, state: nil, display: .disconnected) }
    func getSnapshot(in c: Context, completion: @escaping (StatusEntry) -> Void) {
        completion(c.isPreview ? placeholder(in: c) : entry(WidgetStateFile.standard.read(), at: .now))
    }
    func getTimeline(in _: Context, completion: @escaping (Timeline<StatusEntry>) -> Void) {
        // 상태가 바뀌면 앱이 바로 다시 그리게 한다. 앱이 강제 종료된 경우를 위해 주기적으로도 다시 읽는다.
        completion(.init(entries: [entry(WidgetStateFile.standard.read(), at: .now)], policy: .after(.now.addingTimeInterval(300))))
    }
}

struct StatusView: View {
    let entry: StatusEntry
    /// 시험에서 단색 표시를 그려 볼 때만 바꾼다.
    var forceMonochrome = false
    @Environment(\.widgetRenderingMode) private var mode

    private var look: (lever: LeverPosition, title: String, detail: String) {
        switch entry.display {
        case .setup: (.down, "설정 필요", "눌러서 앱 열기")
        case .connected(let since): (.up, "연결됨", since.map { Self.clock($0) + "부터" } ?? "눌러서 해제")
        case .busy(let t): (.middle, t, "잠시만요")
        case .disconnected, .appNotRunning: (.down, "연결 안 됨", "눌러서 연결")
        case .problem: (.down, "연결 실패", "눌러서 다시 연결")
        case .unknown: (.down, "상태 알 수 없음", "눌러서 연결")
        }
    }
    /// 오른쪽 위의 작은 설정 버튼. 그림은 작게, 누르는 자리는 28pt로 두고 가운데 스위치와 겹치지 않게 한다.
    private func gear(_ mono: Bool, _ size: CGSize) -> some View {
        let u = min(size.width, size.height) / 340
        return Link(destination: entry.state?.url(.panel) ?? URL(string: "\(WidgetState.scheme)://open")!) {
            Image(systemName: "gearshape.fill").font(.system(size: 23 * u, weight: .medium))
                .foregroundStyle(mono ? Color.primary.opacity(0.55) : Color(hex: 0x8d8267, 0.75))
                .shadow(color: mono ? .clear : .white.opacity(0.6), radius: 0, y: 1.5 * u)
                .frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("LeverVPN 패널 열기")
        .position(x: size.width - 42 * u, y: 42 * u)
    }

    static func clock(_ d: Date) -> String { d.formatted(.dateTime.hour().minute().locale(Locale(identifier: "ko_KR"))) }

    var body: some View {
        let mono = forceMonochrome || mode != .fullColor, l = look
        GeometryReader { g in
            let u = min(g.size.width, g.size.height) / 340
            ZStack {
                Canvas { base, size in
                    var c = base; c.translateBy(x: (size.width - 340 * u) / 2, y: (size.height - 340 * u) / 2)
                    c.scaleBy(x: u, y: u)
                    let p = CGPoint(x: 170, y: 148)
                    if mono { SwitchArt.monochromeToggle(c, at: p, scale: 0.54, l.lever) } else {
                        SwitchArt.screw(c, CGPoint(x: 170, y: 34), 12, degrees: -38)
                        SwitchArt.toggle(c, at: p, scale: 0.54, l.lever)
                    }
                }
                VStack(spacing: 2 * u) {
                    Spacer(minLength: 0)
                    Text(l.title).font(.system(size: 30 * u, weight: .bold)).foregroundStyle(mono ? Color.primary : SwitchArt.text)
                    Text(l.detail).font(.system(size: 21 * u, weight: .medium)).foregroundStyle(mono ? Color.primary.opacity(0.75) : SwitchArt.subtext)
                }
                .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 16 * u).padding(.bottom, 22 * u)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("LeverVPN 스위치, \(l.title)")
        .accessibilityHint(WidgetState.action(for: entry.display) == .disconnect ? "누르면 연결을 해제합니다" : l.detail)
        .overlay { GeometryReader { g in gear(mono, g.size) } }
        .containerBackground(for: .widget) { PlateBackground(on: l.lever != .down) }
        // 상태 파일이 아직 없으면 요청 값 없이 앱만 연다.
        .widgetURL(entry.state?.url(WidgetState.action(for: entry.display)) ?? URL(string: "\(WidgetState.scheme)://open"))
    }
}

/// 위젯 전체가 스위치 판이 된다.
struct PlateBackground: View {
    let on: Bool
    var body: some View {
        GeometryReader { g in
            let u = min(g.size.width, g.size.height) / 340
            ZStack {
                Canvas { c, size in let r = CGRect(origin: .zero, size: size); SwitchArt.plate(c, r, Path(r), on: on) }
                ContainerRelativeShape().strokeBorder(SwitchArt.rim.opacity(on ? 1 : 0.5), lineWidth: 6 * u)
            }
        }
    }
}

struct StatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "status", provider: StatusProvider()) { StatusView(entry: $0) }
            .configurationDisplayName("VPN 연결")
            .description("회사 VPN 상태를 보고 한 번 눌러 연결하거나 해제합니다.")
            .supportedFamilies([.systemSmall])
            .contentMarginsDisabled()
    }
}
