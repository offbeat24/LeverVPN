import AppKit
import SwiftUI
import Network
import UserNotifications

/// 메뉴바 아이콘을 왼쪽 클릭했을 때 할 일
enum IconClick: Equatable {
    case connect, disconnect, settings, menu, none

    static func action(phase: Phase, configured: Bool, installed: Bool, clicks: Int) -> IconClick {
        // 두 번 누르기의 두 번째 클릭이 방금 한 일을 되돌리지 않게 한다.
        if clicks > 1 { return .none }
        return switch phase {
        case .connected, .connecting: .disconnect
        case .disconnecting: .none
        // 도우미가 없으면 메뉴에서 설치하게 한다.
        case .disconnected: !installed ? .menu : configured ? .connect : .settings
        }
    }
    var hint: String {
        switch self {
        case .connect: "누르면 연결합니다"
        case .disconnect: "누르면 연결을 해제합니다"
        case .settings: "누르면 설정을 엽니다"
        case .menu: "누르면 메뉴를 엽니다"
        case .none: "해제하는 중입니다"
        }
    }
}

@MainActor final class AppModel: ObservableObject {
    @Published private(set) var status = VPNStatus()
    @Published private(set) var problem: String?
    @Published private(set) var profile: Profile?
    /// 끊긴 뒤 다시 연결하려고 기다리거나 시도하는 중인지
    @Published private(set) var reconnecting = false
    @Published var schedule: ReconnectSchedule {
        didSet {
            guard schedule != oldValue else { return }
            defaults.set(try? JSONEncoder().encode(schedule), forKey: "reconnectSchedule")
            tick()
        }
    }
    /// 화면에 보일 상태. 다시 연결하려고 기다리는 동안도 연결 중으로 보인다.
    var phase: Phase { reconnecting && status.phase == .disconnected ? .connecting : status.phase }
    @AppStorage("preventIdleSleep") var preventIdleSleep = true { didSet { updateSleepGuard() } }

    let store: KeychainStore
    private let helper: HelperClient
    private var lastWake: Date?
    /// 연결을 요청하고 도우미가 받아들이기 전. 이때 늦게 도착한 이전 상태는 무시한다.
    private var requesting = false
    /// 도우미에 연결을 요청했는지. 그 전에 취소하면 요청하지 않는다.
    private var asked = false
    private var reconnector = Reconnector() { didSet { if reconnecting != reconnector.active { reconnecting = reconnector.active } } }
    private var ticker: Timer?
    private let pathMonitor = NWPathMonitor()
    private let defaults: UserDefaults, now: () -> Date, calendar: () -> Calendar
    #if TESTING
    var sent: [String] = []
    #endif
    private var activity: NSObjectProtocol?
    var onChange: () -> Void = {}

    /// live가 거짓이면 실제 네트워크와 잠자기 알림을 받지 않는다.
    init(store: KeychainStore = .init(), helper: HelperClient = .init(), defaults: UserDefaults = .standard,
         now: @escaping () -> Date = { Date() }, calendar: @escaping () -> Calendar = { .autoupdatingCurrent }, live: Bool = true) {
        self.store = store; self.helper = helper; self.defaults = defaults; self.now = now; self.calendar = calendar
        schedule = defaults.data(forKey: "reconnectSchedule").flatMap { try? JSONDecoder().decode(ReconnectSchedule.self, from: $0) } ?? .init()
        do { profile = try store.profile() } catch { problem = Failure.keychain.message }
        helper.onStatus = { [weak self] s in MainActor.assumeIsolated { self?.apply(s) } }
        helper.onLost = { [weak self] in MainActor.assumeIsolated { self?.helperLost() } }
        if live { watch() }
        reload()
    }

    private func watch() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.slept() } }
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.woke() } }
        pathMonitor.pathUpdateHandler = { [weak self] p in
            let online = p.status == .satisfied
            MainActor.assumeIsolated { self?.network(online: online) }
        }
        pathMonitor.start(queue: .main)
    }
    func slept() { reconnector.slept() }
    func woke() { lastWake = now(); reconnector.woke(now()) }
    func network(online: Bool) { reconnector.network(online: online, now()) }

    private var allowed: Bool { schedule.contains(now(), calendar()) }

    /// 다시 연결할 때가 됐는지 본다. 기다리는 동안만 몇 초마다 부른다.
    func tick() {
        switch reconnector.next(now(), allowed: allowed) {
        case .attempt: connect(automatic: true)
        case .expired:
            problem = "VPN 연결이 끊겼습니다. 자동 재연결 시간이 아니어서 다시 연결하지 않았습니다."
            notify("자동 재연결을 멈췄습니다", problem!); onChange()
        case .wait: break
        }
        if !reconnecting { ticker?.invalidate(); ticker = nil }
    }

    /// 도우미 상태를 다시 읽는다. 도우미를 새로 설치한 뒤에도 부른다.
    func reload() {
        if problem == Failure.helperUnavailable.message { problem = nil }
        helper.refresh { [weak self] s in
            MainActor.assumeIsolated { if let s { self?.apply(s) } else { self?.fail(.helperUnavailable) } }
        }
    }

    var title: String {
        if reconnecting { return "다시 연결하는 중…" }
        return switch status.phase {
        case .disconnected: problem == nil ? "연결 안 됨" : "연결 안 됨 (오류)"
        case .connecting: "연결 중…"
        case .connected: "연결됨"
        case .disconnecting: "연결 해제 중…"
        }
    }

    func connect(automatic: Bool = false) {
        guard status.phase == .disconnected else { return }
        if !automatic { reconnector.userConnected() }
        problem = nil
        let request: ConnectRequest
        do {
            let read = { (try self.store.profile(), try self.store.password()) }
            guard case (let p?, let password?) = automatic ? try KeychainPrompt.without(read) : try read() else { return fail(.invalidInput) }
            request = try ConnectRequest(host: p.host, port: p.port, username: p.username, password: password, certificate: p.certificate)
        } catch { return fail(error as? Failure ?? .invalidInput) }
        requestNotificationPermission()
        requesting = true; asked = false
        status = VPNStatus(phase: .connecting); onChange()
        // 상태 알림을 받도록 먼저 등록한 뒤 연결한다. 실패해도 다시 시도하지 않는다.
        helper.refresh { [weak self] s in
            MainActor.assumeIsolated {
                // 도우미에 요청하기 전에 취소했으면 연결하지 않는다.
                guard let self, self.requesting else { return }
                guard s != nil else { self.requesting = false; self.status = VPNStatus(); return self.fail(.helperUnavailable) }
                self.asked = true
                self.helper.connect(request) { f in
                    MainActor.assumeIsolated { self.requesting = false; if let f { self.status = VPNStatus(); self.fail(f) } }
                }
            }
        }
    }

    /// 사용자가 직접 해제하거나 취소한다. 다시 연결하지 않는다.
    func disconnect() {
        reconnector.cancel(); tick()
        if requesting, !asked { requesting = false; status = VPNStatus() } else if status.phase != .disconnected { requesting = false; helper.disconnect() }
        onChange()
    }

    func save(_ p: Profile, password: String?) throws {
        try store.save(p, password: password)
        profile = p; problem = nil; onChange()
    }

    func deleteProfile() { reconnector.cancel(); store.delete(); profile = nil; problem = nil; onChange() }

    private func apply(_ new: VPNStatus) {
        if new.phase != .disconnected { requesting = false } else if requesting { return }
        let old = status
        status = new
        if new.phase == .connected, old.phase != .connected {
            problem = nil
            if reconnecting { notify("VPN에 다시 연결했습니다", "끊겼던 연결을 되살렸습니다.") }
            reconnector.connected(now())
        }
        if new.phase == .disconnected, old.phase != .disconnected {
            if let f = new.failure { ended(f, wasConnected: old.phase == .connected) } else { reconnector.cancel() }
        }
        updateSleepGuard(); onChange()
    }

    private func helperLost() {
        let active = status.phase != .disconnected
        requesting = false; status = VPNStatus(); updateSleepGuard()
        if active { ended(.engineStopped, wasConnected: true) }
        onChange()
    }

    /// 연결이 끊겼거나 연결하지 못했을 때. 정한 시간이면 다시 연결하고, 아니면 이유를 알린다.
    private func ended(_ f: Failure, wasConnected: Bool) {
        let text = DropReason.message(for: f, lastWake: lastWake, now: now())
        switch reconnector.ended(f, now(), allowed: allowed) {
        case .retry:
            problem = nil
            if wasConnected { notify("VPN 연결이 끊겼습니다", "다시 연결하는 중입니다.") }
            if ticker == nil { ticker = .scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } } }
        case .stopped(let wasReconnecting):
            problem = text
            notify(wasReconnecting ? "자동 재연결을 멈췄습니다" : wasConnected ? "VPN 연결이 끊겼습니다" : "VPN에 연결하지 못했습니다", text)
        }
    }

    private func fail(_ f: Failure) {
        if reconnector.state == .attempting { ended(f, wasConnected: false) } else { problem = f.message }
        onChange()
    }

    /// 화면이 잠긴 뒤 Mac이 저절로 잠들면 터널이 끊기므로 연결된 동안만 막는다. 화면 꺼짐과 잠금은 막지 않는다.
    private func updateSleepGuard() {
        let wanted = preventIdleSleep && status.phase == .connected
        if wanted, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: .idleSystemSleepDisabled, reason: "LeverVPN 연결 유지")
        } else if !wanted, let a = activity { ProcessInfo.processInfo.endActivity(a); activity = nil }
    }

    private func requestNotificationPermission() {
        #if !TESTING
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        #endif
    }
    private func notify(_ title: String, _ body: String) {
        #if TESTING
        print("notify", title, body); sent.append(title)
        #else
        let c = UNMutableNotificationContent(); c.title = title; c.body = body; c.sound = .default
        UNUserNotificationCenter.current().add(.init(identifier: UUID().uuidString, content: c, trigger: nil))
        #endif
    }
}
