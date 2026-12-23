import AppKit
import SwiftUI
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
    @AppStorage("preventIdleSleep") var preventIdleSleep = true { didSet { updateSleepGuard() } }

    let store: KeychainStore
    private let helper: HelperClient
    private var lastWake: Date?
    /// 연결을 요청하고 도우미가 받아들이기 전. 이때 늦게 도착한 이전 상태는 무시한다.
    private var requesting = false
    private var activity: NSObjectProtocol?
    var onChange: () -> Void = {}

    init(store: KeychainStore = .init(), helper: HelperClient = .init()) {
        self.store = store; self.helper = helper
        do { profile = try store.profile() } catch { problem = Failure.keychain.message }
        helper.onStatus = { [weak self] s in MainActor.assumeIsolated { self?.apply(s) } }
        helper.onLost = { [weak self] in MainActor.assumeIsolated { self?.helperLost() } }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.lastWake = Date() }
        }
        reload()
    }

    /// 도우미 상태를 다시 읽는다. 도우미를 새로 설치한 뒤에도 부른다.
    func reload() {
        if problem == Failure.helperUnavailable.message { problem = nil }
        helper.refresh { [weak self] s in
            MainActor.assumeIsolated { if let s { self?.apply(s) } else { self?.fail(.helperUnavailable) } }
        }
    }

    var title: String {
        switch status.phase {
        case .disconnected: problem == nil ? "연결 안 됨" : "연결 안 됨 (오류)"
        case .connecting: "연결 중…"
        case .connected: "연결됨"
        case .disconnecting: "연결 해제 중…"
        }
    }

    func connect() {
        guard status.phase == .disconnected else { return }
        problem = nil
        let request: ConnectRequest
        do {
            guard let p = try store.profile(), let password = try store.password() else { return fail(.invalidInput) }
            request = try ConnectRequest(host: p.host, port: p.port, username: p.username, password: password, certificate: p.certificate)
        } catch { return fail(error as? Failure ?? .invalidInput) }
        requestNotificationPermission()
        requesting = true
        status = VPNStatus(phase: .connecting); onChange()
        // 상태 알림을 받도록 먼저 등록한 뒤 연결한다. 실패해도 다시 시도하지 않는다.
        helper.refresh { [weak self] s in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard s != nil else { self.requesting = false; self.status = VPNStatus(); return self.fail(.helperUnavailable) }
                self.helper.connect(request) { f in
                    MainActor.assumeIsolated { self.requesting = false; if let f { self.status = VPNStatus(); self.fail(f) } }
                }
            }
        }
    }

    func disconnect() { helper.disconnect() }

    func save(_ p: Profile, password: String?) throws {
        try store.save(p, password: password)
        profile = p; problem = nil; onChange()
    }

    func deleteProfile() { store.delete(); profile = nil; problem = nil; onChange() }

    private func apply(_ new: VPNStatus) {
        if new.phase != .disconnected { requesting = false } else if requesting { return }
        let old = status
        status = new
        if new.phase == .connected { problem = nil }
        if let f = new.failure, new.phase == .disconnected, old.phase != .disconnected {
            let text = DropReason.message(for: f, lastWake: lastWake, now: Date())
            problem = text
            notify(old.phase == .connected ? "VPN 연결이 끊겼습니다" : "VPN에 연결하지 못했습니다", text)
        }
        updateSleepGuard(); onChange()
    }

    private func helperLost() {
        let active = status.phase != .disconnected
        requesting = false; status = VPNStatus(); updateSleepGuard()
        if active {
            problem = Failure.engineStopped.message
            notify("VPN 연결이 끊겼습니다", problem!)
        }
        onChange()
    }

    private func fail(_ f: Failure) { problem = f.message; onChange() }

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
        print("notify", title, body)
        #else
        let c = UNMutableNotificationContent(); c.title = title; c.body = body; c.sound = .default
        UNUserNotificationCenter.current().add(.init(identifier: UUID().uuidString, content: c, trigger: nil))
        #endif
    }
}
