import Foundation
import SwiftUI

/// 자동 재연결을 쓸 요일과 시간. Mac의 현지 시간을 쓰고, 자정을 넘기면 시작한 요일에 속한다.
struct ReconnectSchedule: Codable, Equatable {
    var enabled = false
    /// Calendar의 요일 번호. 1이 일요일이다.
    var days: Set<Int> = [2, 3, 4, 5, 6]
    /// 하루의 시작부터 센 분
    var start = 9 * 60, end = 18 * 60

    func contains(_ d: Date, _ c: Calendar) -> Bool {
        guard enabled else { return false }
        let p = c.dateComponents([.weekday, .hour, .minute], from: d), day = p.weekday!, m = p.hour! * 60 + p.minute!
        if start < end { return days.contains(day) && (start..<end).contains(m) }
        // 시작과 종료가 같으면 24시간이다.
        return days.contains(day) && m >= start || days.contains((day + 5) % 7 + 1) && m < end
    }
}

/// 언제 다시 연결할지만 정한다. 시계, 네트워크, 엔진은 밖에서 알려 준다.
/// 앱을 다시 열면 처음 상태이므로 저절로 연결하지 않는다.
struct Reconnector {
    enum State: Equatable { case idle, waiting(Date), attempting }
    enum Next { case attempt, wait, expired }
    enum Ended { case retry, stopped(wasReconnecting: Bool) }

    /// 서버에 로그인했을 수 있는 실패는 계정이 잠기지 않게 이만큼만 허용한다.
    static let loginLimit = 3
    static let firstDelay: TimeInterval = 5, maxDelay: TimeInterval = 300, stableAfter: TimeInterval = 300

    private(set) var state = State.idle
    var active: Bool { state != .idle }
    private var wanted = false, online = true, asleep = false
    private var tries = 0, logins = 0, connectedAt: Date?

    /// 사용자가 직접 연결했을 때만 다시 연결할 자격이 생긴다.
    mutating func userConnected() { reset(); wanted = true }
    mutating func cancel() { reset(); wanted = false }
    private mutating func reset() { state = .idle; tries = 0; logins = 0; connectedAt = nil }

    mutating func connected(_ now: Date) { state = .idle; connectedAt = now }

    /// 연결돼 있다가 끊겼거나 시도가 실패했을 때
    mutating func ended(_ f: Failure, _ now: Date, allowed: Bool) -> Ended {
        let retrying = state == .attempting
        guard wanted, retrying || connectedAt != nil else { cancel(); return .stopped(wasReconnecting: false) }
        if let c = connectedAt {
            connectedAt = nil
            // 오래 유지된 연결이면 새로 센다. 금방 끊기기를 반복하면 로그인도 반복되므로 함께 센다.
            if now.timeIntervalSince(c) >= Self.stableAfter { tries = 0; logins = 0 } else { logins += 1 }
        } else {
            switch f {
            // 서버에 닿기 전의 실패는 로그인하지 않았으므로 세지 않는다.
            case .dnsLookup, .unreachable: break
            case .lostConnection, .engineStopped, .timeout, .tls, .ppp, .otherVPN, .allocation: logins += 1
            // 다시 해도 되지 않거나 사용자가 확인해야 하는 실패
            case .authentication, .certificateMismatch, .tunnelDenied, .invalidInput, .helperUnavailable, .installation, .keychain, .keychainWrite:
                cancel(); return .stopped(wasReconnecting: true)
            }
        }
        guard allowed, logins < Self.loginLimit else { cancel(); return .stopped(wasReconnecting: retrying) }
        state = .waiting(now + min(Self.maxDelay, Self.firstDelay * pow(2, Double(min(tries, 10)))))
        tries += 1
        return .retry
    }

    mutating func next(_ now: Date, allowed: Bool) -> Next {
        guard case .waiting(let t) = state else { return .wait }
        if asleep { return .wait }
        guard allowed else { cancel(); return .expired }
        // 시계가 뒤로 바뀌어도 너무 오래 기다리지 않는다.
        if t.timeIntervalSince(now) > Self.maxDelay { state = .waiting(now + Self.maxDelay) }
        guard online, now >= t else { return .wait }
        state = .attempting
        return .attempt
    }

    mutating func network(online new: Bool, _ now: Date) {
        if new, !online { hurry(now) }
        online = new
    }
    mutating func slept() { asleep = true }
    mutating func woke(_ now: Date) { asleep = false; hurry(now) }

    /// 네트워크가 돌아왔으면 길어진 간격을 기다리지 않는다. 로그인 횟수는 그대로 센다.
    private mutating func hurry(_ now: Date) {
        guard case .waiting = state else { return }
        tries = 0; state = .waiting(now + Self.firstDelay)
    }
}

/// 설정 화면의 자동 재연결 부분
struct ReconnectSection: View {
    @Binding var schedule: ReconnectSchedule
    private static let names = [2: "월", 3: "화", 4: "수", 5: "목", 6: "금", 7: "토", 1: "일"]
    private static let zone = TimeZone(secondsFromGMT: 0)!

    var body: some View {
        Section("자동 재연결") {
            Toggle("정한 시간에 끊기면 다시 연결", isOn: $schedule.enabled)
            if schedule.enabled {
                HStack(spacing: 6) {
                    Text("요일"); Spacer()
                    ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { d in
                        Toggle(Self.names[d]!, isOn: Binding { schedule.days.contains(d) } set: { on in
                            if on { schedule.days.insert(d) } else { schedule.days.remove(d) }
                        }).toggleStyle(.button)
                    }
                }
                HStack {
                    Text("시간"); Spacer()
                    time("시작 시각", $schedule.start); Text("부터"); time("종료 시각", $schedule.end); Text("까지")
                }
                Text(note).font(.caption).foregroundStyle(schedule.days.isEmpty ? Color.red : Color.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var note: String {
        if schedule.days.isEmpty { return "요일을 하나 이상 고르세요." }
        let span = schedule.start == schedule.end ? "24시간 동안 다시 연결합니다. " : schedule.start > schedule.end ? "다음 날까지 이어집니다. " : ""
        return span + "직접 해제하면 다시 연결하지 않습니다. 시작 시각이 돼도 저절로 연결하지는 않습니다."
    }

    /// 시각만 다루므로 서머타임이 없는 고정 시간대로 바꾼다.
    private func time(_ name: String, _ m: Binding<Int>) -> some View {
        DatePicker(name, selection: Binding { Date(timeIntervalSince1970: Double(m.wrappedValue) * 60) } set: { d in
            m.wrappedValue = (Int(d.timeIntervalSince1970 / 60) % 1440 + 1440) % 1440
        }, displayedComponents: .hourAndMinute).labelsHidden().environment(\.timeZone, Self.zone)
    }
}
