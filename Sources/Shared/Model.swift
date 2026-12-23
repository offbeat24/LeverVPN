import Foundation

enum Phase: String, Codable { case disconnected, connecting, connected, disconnecting }

enum Failure: String, Codable, CaseIterable, Error {
    case invalidInput, certificateMismatch, authentication, tunnelDenied, allocation
    case dnsLookup, unreachable, tls, ppp, timeout
    case lostConnection, engineStopped, otherVPN, helperUnavailable, installation, keychain, keychainWrite
}

struct VPNStatus: Codable, Equatable {
    var phase: Phase = .disconnected
    var failure: Failure?
    var connectedAt: Date?
    /// 서버가 DNS를 내려줬지만 첫 버전은 시스템 DNS를 바꾸지 않는다.
    var serverDNSIgnored = false
    var routesIncomplete = false
}

/// 도우미가 받는 유일한 입력. 엔진 옵션, 경로, 인수는 받지 않는다.
struct ConnectRequest: Equatable {
    let host: String, port: Int, username: String, password: String, certificate: String

    enum Problem: String, Error, CaseIterable { case host, port, username, password, certificate }

    // 엔진은 긴 값을 조용히 잘라내므로 그 전에 거부한다.
    static let maxHost = 253, maxUsername = 64, maxPassword = 255

    init(host: String, port: Int, username: String, password: String, certificate: String) throws {
        guard Self.isHost(host) else { throw Problem.host }
        guard (1...65535).contains(port) else { throw Problem.port }
        guard Self.isValue(username, max: Self.maxUsername) else { throw Problem.username }
        guard Self.isValue(password, max: Self.maxPassword) else { throw Problem.password }
        guard Self.isFingerprint(certificate) else { throw Problem.certificate }
        self.host = host; self.port = port; self.username = username
        self.password = password; self.certificate = certificate
    }

    static func isHost(_ s: String) -> Bool {
        guard !s.isEmpty, s.utf8.count <= maxHost else { return false }
        return s.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
            !label.isEmpty && label.utf8.count <= 63 && label.first != "-" && label.last != "-"
                && label.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 }
        }
    }

    static func isFingerprint(_ s: String) -> Bool {
        s.utf8.count == 64 && s.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    /// 엔진 설정은 한 줄에 하나이고 값의 앞뒤 공백을 지운다. 줄바꿈·제어 문자와 앞뒤 공백을 막는다.
    static func isValue(_ s: String, max: Int) -> Bool {
        guard !s.isEmpty, s.utf8.count <= max,
              !s.unicodeScalars.contains(where: { $0.value < 0x20 || (0x7f...0x9f).contains($0.value) || $0.value == 0x2028 || $0.value == 0x2029 })
        else { return false }
        return s.first != " " && s.last != " "
    }

    /// 표준 입력으로만 전달한다. DNS는 바꾸지 않고, 전체 경로를 받아도 기본 경로를 덮어쓰지 않는다.
    var engineConfig: String {
        """
        host = \(host)
        port = \(port)
        username = \(username)
        password = \(password)
        trusted-cert = \(certificate)
        set-routes = 1
        half-internet-routes = 1
        set-dns = 0
        pppd-use-peerdns = 0

        """
    }
}

/// 엔진 출력으로 상태를 만든다. 원문은 주소를 담을 수 있으므로 저장하지 않는다.
struct EngineSession {
    private(set) var status = VPNStatus(phase: .connecting)
    private(set) var gatewayRoute: String?
    private var cause: Failure?
    private var wasConnected = false
    private var stopRequested = false

    private static let failures: [(String, Failure)] = [
        ("Gateway certificate validation failed", .certificateMismatch),
        ("Unable to get gateway certificate", .certificateMismatch),
        ("Could not authenticate to gateway.", .authentication),
        ("Could not authenticate to the gateway.", .tunnelDenied),
        ("VPN allocation request failed", .allocation),
        ("Could not get VPN configuration", .allocation),
        ("Could not start tunnel", .tunnelDenied),
        ("getaddrinfo:", .dnsLookup),
        ("SSL_connect:", .tls),
        ("Timed out waiting for the ppp interface", .ppp),
        ("not spawned with root privileges", .installation),
        ("pppd:", .ppp),
        ("connect:", .unreachable),
    ]

    mutating func consume(_ line: String, now: Date = Date()) {
        if line.hasPrefix("add host "), gatewayRoute == nil {
            let ip = String(line.dropFirst(9).prefix { $0 != ":" })
            if Self.isIPv4(ip) { gatewayRoute = ip }
        } else if line.hasPrefix("INFO:") {
            if line.contains("Tunnel is up and running."), !stopRequested {
                wasConnected = true
                status.phase = .connected; status.connectedAt = now
            } else if line.contains("Got addresses:"), let r = line.range(of: "ns [") {
                let servers = line[r.upperBound...].prefix { $0 != "]" }.split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                status.serverDNSIgnored = servers.contains { Self.isIPv4($0) && $0 != "0.0.0.0" }
            }
        } else if line.hasPrefix("WARN:"), line.contains("route table is incomplete") {
            status.routesIncomplete = true
        } else if line.hasPrefix("ERROR:"), cause == nil {
            cause = Self.failures.first { line.contains($0.0) }?.1
        }
    }

    mutating func requestStop(because failure: Failure? = nil) {
        guard !stopRequested else { return }
        stopRequested = true
        if let failure { cause = failure } else { cause = nil }
        status.phase = .disconnecting
    }

    mutating func exited() {
        let failure: Failure?
        if stopRequested { failure = cause } else if wasConnected { failure = .lostConnection } else { failure = cause ?? .engineStopped }
        status = VPNStatus(phase: .disconnected, failure: failure)
    }

    static func isIPv4(_ s: String) -> Bool { var a = in_addr(); return inet_pton(AF_INET, s, &a) == 1 }
}
