import Foundation

// 자동 재연결을 가짜 시계, 가짜 네트워크, 가짜 도우미로 시험한다. 사용법: reconnect <시험용 Keychain 이름>
var bad = 0
func ok(_ name: String, _ v: Bool) { print(v ? "통과" : "실패", name); if !v { bad += 1 } }
func calendar(_ zone: String) -> Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: zone)!; return c }
let seoul = calendar("Asia/Seoul")
/// 2026년 12월. 21일이 월요일이다.
func at(_ day: Int, _ h: Int, _ m: Int = 0, _ s: Int = 0, _ c: Calendar = seoul) -> Date { c.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: m, second: s))! }

// 시간 계산
var work = ReconnectSchedule(); work.enabled = true
ok("시작 시각은 포함, 종료 시각은 제외", work.contains(at(21, 9), seoul) && !work.contains(at(21, 8, 59, 59), seoul) && work.contains(at(21, 17, 59, 59), seoul) && !work.contains(at(21, 18), seoul))
ok("고르지 않은 요일은 제외", work.contains(at(25, 12), seoul) && !work.contains(at(26, 12), seoul) && !work.contains(at(27, 12), seoul))
ok("기본은 꺼짐", !ReconnectSchedule().enabled && !ReconnectSchedule().contains(at(21, 12), seoul))
var night = ReconnectSchedule(enabled: true, days: [6], start: 22 * 60, end: 6 * 60)
ok("자정을 넘기면 시작한 요일에 속함", night.contains(at(25, 23), seoul) && night.contains(at(26, 0), seoul) && night.contains(at(26, 5, 59), seoul)
   && !night.contains(at(26, 6), seoul) && !night.contains(at(25, 3), seoul) && !night.contains(at(26, 23), seoul))
night.days = [7]; ok("토요일 밤은 일요일 새벽까지", night.contains(at(27, 3), seoul) && !night.contains(at(26, 3), seoul))
night.days = [1]; ok("일요일 밤은 월요일 새벽까지", night.contains(at(28, 3), seoul) && !night.contains(at(27, 3), seoul))
let full = ReconnectSchedule(enabled: true, days: [2], start: 540, end: 540)
ok("시작과 종료가 같으면 24시간", full.contains(at(21, 9), seoul) && full.contains(at(22, 8, 59), seoul) && !full.contains(at(22, 9), seoul))
ok("시간대가 바뀌면 그곳의 시각을 씀", !work.contains(at(21, 9), calendar("America/New_York")) && work.contains(at(21, 9, 0, 0, calendar("America/New_York")), calendar("America/New_York")))
ok("요일이 없으면 동작하지 않음", !ReconnectSchedule(enabled: true, days: []).contains(at(21, 12), seoul))

/// 도우미 대신 요청을 세고, 시험이 정한 결과를 돌려준다.
final class FakeHelper: HelperClient {
    var logins = 0, stops = 0, reject: Failure?
    override func refresh(_ done: @escaping (VPNStatus?) -> Void) { done(VPNStatus()) }
    override func connect(_ r: ConnectRequest, _ done: @escaping (Failure?) -> Void) {
        logins += 1
        if let reject { return done(reject) }
        onStatus(VPNStatus(phase: .connecting)); done(nil)
    }
    override func disconnect(_ done: @escaping () -> Void = {}) { stops += 1; onStatus(VPNStatus()) }
    func up() { onStatus(VPNStatus(phase: .connected)) }
    func down(_ f: Failure) { onStatus(VPNStatus(phase: .disconnected, failure: f)) }
}

@MainActor final class World {
    let helper = FakeHelper(), model: AppModel, box = Box()
    final class Box { var now = at(21, 10), calendar = seoul }
    init(_ s: ReconnectSchedule, _ store: KeychainStore, _ d: UserDefaults) {
        let b = box
        model = AppModel(store: store, helper: helper, defaults: d, now: { b.now }, calendar: { b.calendar }, live: false)
        model.schedule = s; model.sent = []
    }
    /// 가짜 시계를 1초씩 돌린다.
    func run(_ seconds: Int) { for _ in 0..<seconds { box.now += 1; model.tick() } }
    func open() { model.connect(); helper.up() }
    var waiting: Bool { model.reconnecting && model.status.phase == .disconnected }
}

MainActor.assumeIsolated {
    let store = KeychainStore(service: CommandLine.arguments[1]), suite = CommandLine.arguments[1], d = UserDefaults(suiteName: suite)!
    defer { store.delete(); d.removePersistentDomain(forName: suite) }
    try! store.save(Profile(host: "vpn.example.test", port: 443, username: "u", certificate: String(repeating: "ab", count: 32)), password: "p")
    @MainActor func world(_ s: ReconnectSchedule = work) -> World { World(s, store, d) }

    var w = world(ReconnectSchedule()); w.open(); w.run(600); w.helper.down(.lostConnection); w.run(600)
    ok("꺼져 있으면 지금처럼 알림만", w.helper.logins == 1 && !w.model.reconnecting && w.model.problem != nil && w.model.sent.count == 1)

    w = world(); w.open(); w.run(600); w.helper.down(.lostConnection)
    ok("끊기면 재연결 중으로 표시", w.waiting && w.model.phase == .connecting && w.model.title == "다시 연결하는 중…" && w.model.problem == nil)
    w.run(4); let early = w.helper.logins; w.run(1); w.helper.up()
    ok("잠시 뒤 다시 연결", early == 1 && w.helper.logins == 2 && !w.model.reconnecting && w.model.status.phase == .connected && w.model.sent.count == 2)

    w = world(); w.run(3600); ok("연결한 적이 없으면 시작 시각이 돼도 연결하지 않음", w.helper.logins == 0)
    w = world(); w.model.connect(); w.helper.down(.unreachable); w.run(600); ok("처음 연결의 실패는 반복하지 않음", w.helper.logins == 1 && w.model.problem != nil)

    w = world(); w.open(); w.model.disconnect(); w.run(600); ok("직접 해제하면 다시 연결하지 않음", w.helper.logins == 1 && !w.model.reconnecting)
    w.open(); w.run(600); w.helper.down(.lostConnection); w.run(5); ok("다음에 직접 연결하면 다시 적용", w.helper.logins == 3)

    w = world(); w.open(); w.run(600); w.helper.down(.lostConnection); w.model.disconnect(); w.run(600)
    ok("기다리는 중에 누르면 취소", w.helper.logins == 1 && !w.model.reconnecting && w.model.problem == nil)
    w = world(); w.open(); w.run(600); w.helper.down(.lostConnection); w.run(5); w.model.disconnect(); w.run(600)
    ok("시도하는 중에 누르면 취소", w.helper.logins == 2 && w.helper.stops == 1 && !w.model.reconnecting)

    for f in [Failure.authentication, .certificateMismatch, .tunnelDenied] {
        w = world(); w.open(); w.run(600); w.helper.down(.lostConnection); w.run(5); w.model.sent = []; w.helper.down(f); w.run(3600)
        ok("한 번에 멈추고 알림: \(f)", w.helper.logins == 2 && !w.model.reconnecting && w.model.problem == f.message && w.model.sent.count == 1)
    }

    w = world(); w.open(); w.run(600); w.helper.down(.lostConnection)
    var times: [Date] = []
    for _ in 0..<5000 { let n = w.helper.logins; w.run(1); if w.helper.logins > n { times.append(w.box.now); w.helper.down(.unreachable) } }
    let gaps = zip(times.dropFirst(), times).map { Int($0.0.timeIntervalSince($0.1)) }
    ok("간격은 늘어나다가 5분을 넘지 않음", Array(gaps.prefix(6)) == [10, 20, 40, 80, 160, 300] && gaps.dropFirst(5).allSatisfy { $0 == 300 })

    w = world(); w.open(); w.run(600); w.helper.down(.lostConnection); w.model.sent = []
    for _ in 0..<3600 { let n = w.helper.logins; w.run(1); if w.helper.logins > n { w.helper.down(.timeout) } }
    ok("원인을 알 수 없는 실패는 3번까지만", w.helper.logins == 1 + 3 && !w.model.reconnecting && w.model.sent.count == 1)
    w = world(); w.open(); w.run(600); w.helper.down(.lostConnection)
    for _ in 0..<3600 { let n = w.helper.logins; w.run(1); if w.helper.logins > n { w.helper.up(); w.run(20); w.helper.down(.lostConnection) } }
    ok("연결되자마자 끊기기를 반복해도 3번까지만", w.helper.logins == 1 + 3 && !w.model.reconnecting)

    w = world(); w.open(); w.run(600); w.model.network(online: false); w.helper.down(.lostConnection); w.run(3600)
    let offline = w.helper.logins; w.model.network(online: true); w.run(5)
    ok("네트워크가 없으면 기다렸다가 돌아오면 시도", offline == 1 && w.helper.logins == 2)

    w = world(); w.open(); w.run(600); w.model.slept(); w.helper.down(.lostConnection); w.run(3600)
    let slept = w.helper.logins; w.model.network(online: false); w.model.woke(); w.run(30)
    let noNet = w.helper.logins; w.model.network(online: true); w.run(5)
    ok("잠자기 중에는 쉬고 깨어나 네트워크가 돌아오면 시도", slept == 1 && noNet == 1 && w.helper.logins == 2)

    w = world(); w.box.now = at(21, 17, 50); w.open(); w.model.network(online: false); w.run(420); w.helper.down(.lostConnection); w.run(400)
    ok("종료 시각이 지나면 재연결을 멈춤", !w.model.reconnecting && w.helper.logins == 1 && w.model.problem != nil)
    w = world(); w.box.now = at(21, 17, 50); w.open(); w.run(1200)
    ok("종료 시각이 지나도 연결은 끊지 않음", w.model.status.phase == .connected && w.helper.stops == 0)
    w.helper.down(.lostConnection); w.run(60); ok("정한 시간 밖에서 끊기면 알림만", w.helper.logins == 1 && !w.model.reconnecting)

    w = world(); w.open(); w.run(600); w.helper.down(.lostConnection); w.box.calendar = calendar("America/New_York"); w.run(10)
    ok("기다리는 중에 시간대가 바뀌면 새 시각으로 판단", w.helper.logins == 1 && !w.model.reconnecting)
    w = world(); w.open(); w.run(600); w.helper.down(.lostConnection); w.model.schedule.enabled = false
    ok("기다리는 중에 끄면 바로 멈춤", !w.model.reconnecting)

    w = world(); w.open(); w.run(600); w.helper.down(.lostConnection); w.helper.reject = .otherVPN; w.run(600)
    ok("다른 VPN이 켜져 있으면 3번까지만", w.helper.logins == 1 + 3 && !w.model.reconnecting)

    w = world(); w.open(); w.run(600); w.helper.down(.lostConnection)
    let again = AppModel(store: store, helper: FakeHelper(), defaults: d, now: { at(21, 11) }, calendar: { seoul }, live: false)
    ok("앱을 다시 열면 설정은 남고 저절로 연결하지 않음", again.schedule == work && !again.reconnecting && again.status.phase == .disconnected)

    let s = WidgetState(phase: w.model.phase, configured: true, reconnecting: w.model.reconnecting, updatedAt: Date(), token: "")
    ok("위젯에 재연결 중을 보이고 누르면 취소", s.display(now: Date()) == .busy("다시 연결 중…") && WidgetState.action(for: s.display(now: Date())) == .disconnect
       && IconClick.action(phase: w.model.phase, configured: true, installed: true, clicks: 1) == .disconnect)
}
exit(bad == 0 ? 0 : 1)
