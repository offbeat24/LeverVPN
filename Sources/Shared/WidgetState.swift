import Foundation

enum WidgetAction: String { case connect, disconnect, panel }

/// 앱이 쓰고 위젯이 읽는 상태. 주소, 아이디, 비밀번호는 넣지 않는다.
struct WidgetState: Codable, Equatable {
    var phase: Phase
    var hasProblem = false
    var configured = false
    var connectedAt: Date?
    var reconnecting: Bool?
    var updatedAt: Date
    /// 다른 앱이나 웹페이지가 위젯인 척 요청하지 못하게 하는 값. 이 파일은 사용자 본인만 읽을 수 있다.
    var token: String

    static let heartbeat: TimeInterval = 60, staleAfter: TimeInterval = 180
    static let scheme = "levervpn"

    enum Display: Equatable { case setup, connected(Date?), busy(String), disconnected, problem, appNotRunning, unknown }

    /// 앱이 끝나면 터널도 끝나므로, 앱의 갱신이 멈췄으면 연결됨으로 표시하지 않는다.
    func display(now: Date) -> Display {
        if !configured { return .setup }
        if updatedAt == .distantPast { return .appNotRunning }
        if !(-60...Self.staleAfter).contains(now.timeIntervalSince(updatedAt)) { return .unknown }
        return switch phase {
        case .connected: .connected(connectedAt)
        case .connecting: .busy(reconnecting == true ? "다시 연결 중…" : "연결 중…")
        case .disconnecting: .busy("해제 중…")
        case .disconnected: hasProblem ? .problem : .disconnected
        }
    }

    /// 보이는 상태에 맞는 요청만 담는다. 표시가 늦어도 반대 동작을 하지 않는다.
    static func action(for d: Display) -> WidgetAction {
        switch d {
        case .connected, .busy: .disconnect
        case .setup, .disconnected, .problem, .appNotRunning, .unknown: .connect
        }
    }

    func url(_ a: WidgetAction) -> URL? { URL(string: "\(Self.scheme)://\(a.rawValue)?token=\(token)") }

    static func action(from url: URL, token: String) -> WidgetAction? {
        guard isToken(token), url.scheme?.lowercased() == scheme, let host = url.host(), let a = WidgetAction(rawValue: host),
              url.path().isEmpty, url.query() == "token=" + token else { return nil }
        return a
    }

    static func isToken(_ s: String) -> Bool { ConnectRequest.isFingerprint(s) }
    static func newToken() -> String {
        var g = SystemRandomNumberGenerator()
        return (0..<32).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max, using: &g)) }.joined()
    }
}

struct WidgetStateFile {
    let directory: String
    var path: String { directory + "/widget.json" }

    /// 위젯은 샌드박스 안에서 실행되어 NSHomeDirectory가 실제 홈이 아니다.
    static var standard: WidgetStateFile {
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return .init(directory: home + "/Library/Application Support/LeverVPN")
    }

    func read() -> WidgetState? {
        guard let d = FileManager.default.contents(atPath: path), d.count < 4096,
              let s = try? JSONDecoder().decode(WidgetState.self, from: d), WidgetState.isToken(s.token) else { return nil }
        return s
    }

    @discardableResult func write(_ s: WidgetState) -> Bool {
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let d = try? JSONEncoder().encode(s) else { return false }
        let tmp = path + ".new"; unlink(tmp)
        let fd = open(tmp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { return false }
        let ok = d.withUnsafeBytes { Foundation.write(fd, $0.baseAddress, $0.count) } == d.count
        close(fd)
        return ok && rename(tmp, path) == 0
    }
}
