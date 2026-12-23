import Foundation

// Xcode 없이 돌리는 작은 테스트 실행기
var failed = 0, passed = 0
func check(_ ok: Bool, _ name: String) { if ok { passed += 1 } else { failed += 1; print("FAIL", name) } }

let digest = String(repeating: "ab", count: 32)
func request(host: String = "vpn.example.test", port: Int = 443, user: String = "user", pass: String = "p", cert: String = digest) -> ConnectRequest? {
    try? ConnectRequest(host: host, port: port, username: user, password: pass, certificate: cert)
}
let work = CommandLine.arguments[1], fake = CommandLine.arguments[2]

func testValidation() {
    check(request() != nil, "정상 입력")
    for h in ["", "a b", "a\nport = 1", "-x", "x-", "a..b", "호스트", "a/b", "a:1", "a;b", String(repeating: "a", count: 64), "a."] { check(request(host: h) == nil, "주소 거부 \(h.debugDescription)") }
    check(request(host: "192.0.2.1") != nil, "IP 주소")
    for p in [0, -1, 65536] { check(request(port: p) == nil, "포트 거부 \(p)") }
    for v in ["", "x\ny", "x\r", "x\0y", " x", "x ", "x\t", "x\u{2028}y", "x\u{85}y"] {
        check(request(user: v) == nil, "아이디 거부 \(v.debugDescription)"); check(request(pass: v) == nil, "비밀번호 거부 \(v.debugDescription)")
    }
    check(request(user: String(repeating: "a", count: 65)) == nil, "긴 아이디")
    check(request(pass: String(repeating: "가", count: 86)) == nil, "긴 비밀번호는 바이트로 계산")
    check(request(pass: "a#b=c d\"\\한글") != nil, "특수문자 비밀번호")
    for c in ["", digest.uppercased(), String(digest.dropLast()), digest + "a", String(repeating: "g", count: 64)] { check(request(cert: c) == nil, "지문 거부") }
    let lines = request(user: "u=1", pass: "a#b")!.engineConfig.split(separator: "\n")
    check(lines.count == 9 && lines.contains("password = a#b") && lines.contains("set-dns = 0"), "엔진 설정 줄 수")
}

func session(_ lines: [String]) -> EngineSession { var s = EngineSession(); lines.forEach { s.consume($0) }; return s }
func testSession() {
    let up = ["INFO:   Connected to gateway.", "INFO:   Authenticated.", "INFO:   Got addresses: [192.0.2.10], ns [0.0.0.0, 0.0.0.0]",
              "add host 192.0.2.1: gateway 198.51.100.1", "INFO:   Tunnel is up and running."]
    var s = session(Array(up.dropLast())); check(s.status.phase == .connecting, "터널 전에는 연결 중")
    s = session(up)
    check(s.status.phase == .connected && s.status.connectedAt != nil && !s.status.serverDNSIgnored, "연결됨")
    check(s.gatewayRoute == "192.0.2.1", "서버 경로 기억")
    var d = s; d.exited(); check(d.status == VPNStatus(failure: .lostConnection), "연결 뒤 종료는 끊김")
    d = s; d.requestStop(); check(d.status.phase == .disconnecting, "해제 중"); d.exited(); check(d.status == VPNStatus(), "직접 해제는 오류 아님")
    d = session([]); d.requestStop(); d.consume("INFO:   Tunnel is up and running."); check(d.status.phase == .disconnecting, "해제 요청 뒤 연결됨으로 돌아가지 않음")
    d = session([]); d.requestStop(because: .timeout); d.exited(); check(d.status.failure == .timeout, "시간 초과")
    d = session([]); d.exited(); check(d.status.failure == .engineStopped, "원인 모를 종료")
    check(session(["add host 1.2.3.4; rm -rf /: gateway x"]).gatewayRoute == nil, "이상한 경로 무시")
    check(session(["INFO:   Got addresses: [192.0.2.10], ns [192.0.2.53, 0.0.0.0]"]).status.serverDNSIgnored, "DNS 내려옴 표시")
    let cases: [(String, Failure)] = [
        ("ERROR:  Gateway certificate validation failed, and", .certificateMismatch),
        ("ERROR:  Could not authenticate to gateway. Please check the password, client certificate, etc.", .authentication),
        ("ERROR:  Could not authenticate to the gateway. Please make sure tunnel mode is allowed", .tunnelDenied),
        ("ERROR:  VPN allocation request failed (x).", .allocation), ("ERROR:  getaddrinfo: nodename nor servname", .dnsLookup),
        ("ERROR:  connect: Connection refused", .unreachable), ("ERROR:  SSL_connect: x", .tls), ("ERROR:  pppd: x", .ppp),
        ("ERROR:  This process was not spawned with root privileges, which are required.", .installation)]
    for (l, f) in cases { var x = session([l, "ERROR:  pppd: later"]); x.exited(); check(x.status.failure == f, "오류 해석 \(f)") }
    check(Failure.allCases.allSatisfy { !$0.message.isEmpty }, "모든 오류에 안내 문구")
    let now = Date()
    check(DropReason.message(for: .lostConnection, lastWake: now.addingTimeInterval(-20), now: now).contains("잠자기"), "잠자기 원인")
    check(!DropReason.message(for: .lostConnection, lastWake: now.addingTimeInterval(-900), now: now).contains("잠자기"), "오래된 잠자기는 원인 아님")
    check(!DropReason.message(for: .authentication, lastWake: now, now: now).contains("잠자기"), "다른 오류는 그대로")
}

func testFiles() {
    let fm = FileManager.default, root = work + "/sec"; try? fm.removeItem(atPath: root)
    try! fm.createDirectory(atPath: root + "/d", withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
    let f = root + "/d/f"; fm.createFile(atPath: f, contents: Data(), attributes: [.posixPermissions: 0o644])
    let ok = { SecureFiles.isProtected(f, owner: getuid(), root: root) }
    check(ok(), "보호된 파일"); check(!SecureFiles.isProtected(f, owner: 0, root: root), "소유자 다름")
    chmod(f, 0o666); check(!ok(), "누구나 쓰는 파일"); chmod(f, 0o644)
    chmod(root + "/d", 0o775); check(!ok(), "그룹이 쓰는 폴더"); chmod(root + "/d", 0o755)
    symlink(f, root + "/d/l"); check(!SecureFiles.isProtected(root + "/d/l", owner: getuid(), root: root), "심볼릭 링크")
    check(!SecureFiles.isProtected(root + "/d/none", owner: getuid(), root: root), "없는 파일")
    check(!SecureFiles.isProtected("/opt/homebrew/bin/openfortivpn"), "Homebrew 엔진은 거부")
    check(SecureFiles.isProtected("/usr/sbin/pppd"), "시스템 pppd는 통과")
    let hash = String(repeating: "0a", count: 20)
    check(AllowedClient(data: Data("{\"cdhash\":\"\(hash)\",\"uid\":501}".utf8))?.requirement == "cdhash H\"\(hash)\"", "허용 앱")
    check(AllowedClient(data: Data("{\"cdhash\":\"\(hash)\",\"uid\":0}".utf8)) == nil, "root 호출자 거부")
    check(AllowedClient(data: Data("{\"cdhash\":\"x\\\" or anchor apple\",\"uid\":501}".utf8)) == nil, "서명 조건 끼워넣기 거부")
}

func run(_ user: String, connect: TimeInterval = 5, stopAt: Phase? = nil, other: Bool = false) -> (states: [VPNStatus], routes: [String], journal: SessionJournal.Entry?, seconds: Double, error: Failure?) {
    let q = DispatchQueue(label: "t." + user), j = try! SessionJournal(directory: work + "/run-" + user)
    var states: [VPNStatus] = [], routes: [String] = [], error: Failure?
    let done = DispatchSemaphore(value: 0), t = Date()
    let r = EngineRunner(options: .init(enginePath: fake, environment: [:], connectTimeout: connect, stopTimeout: 1,
                                        otherVPNActive: { other }, deleteRoute: { routes.append($0) }), journal: j, queue: q)
    r.onChange = { s in
        states.append(s)
        if s.phase == stopAt { q.async { r.stop() } }
        if s.phase == .disconnected { done.signal() }
    }
    q.sync { do { try r.start(request(user: user)!) } catch let e { error = e as? Failure; done.signal() } }
    if done.wait(timeout: .now() + 10) == .timedOut { check(false, "\(user) 끝나지 않음") }
    return q.sync { (states, routes, j.load(), Date().timeIntervalSince(t), error) }
}
func testRunner() {
    let names = ["ok", "badcert", "badauth", "drop", "crash", "hang", "stubborn", "cancel"]
    var results: [String: (states: [VPNStatus], routes: [String], journal: SessionJournal.Entry?, seconds: Double, error: Failure?)] = [:]
    let lock = NSLock()
    DispatchQueue.concurrentPerform(iterations: names.count) { i in
        let n = names[i]
        let r = n == "ok" ? run(n, stopAt: .connected) : n == "cancel" ? run(n, stopAt: .connecting)
            : run(n, connect: n == "hang" || n == "stubborn" ? 0.5 : 5)
        lock.lock(); results[n] = r; lock.unlock()
    }
    check(results["ok"]!.states.map(\.phase) == [.connecting, .connected, .disconnecting, .disconnected] && results["ok"]!.states.last!.failure == nil, "연결 후 해제")
    check(results["ok"]!.routes == ["192.0.2.1"], "해제 뒤 서버 경로 정리")
    check(results["badcert"]!.states.last!.failure == .certificateMismatch, "인증서 불일치"); check(results["badcert"]!.routes.isEmpty, "경로가 없으면 정리 안 함")
    check(results["badauth"]!.states.last!.failure == .authentication, "로그인 거부")
    check(results["drop"]!.states.last!.failure == .lostConnection, "끊김")
    check(results["crash"]!.states.last!.failure == .lostConnection && results["crash"]!.routes == ["192.0.2.1"], "엔진 강제 종료 뒤 경로 정리")
    check(results["hang"]!.states.last!.failure == .timeout, "연결 시간 초과")
    check(results["stubborn"]!.states.last!.failure == .timeout && results["stubborn"]!.seconds < 4, "버티는 엔진 강제 종료")
    check(results["cancel"]!.states.last! == VPNStatus(), "연결 중 취소")
    check(results.values.allSatisfy { $0.journal == nil }, "끝나면 기록 삭제")
    check(run("other", other: true).error == .otherVPN, "다른 VPN이 있으면 거부")
}
func testRecovery() {
    let j = try! SessionJournal(directory: work + "/run-recover"); var routes: [String] = []
    var st = stat(); stat(work + "/run-recover", &st); check(st.st_mode & 0o777 == 0o700, "기록 폴더 권한")
    let null = open("/dev/null", O_RDWR); var p: [Int32] = [0, 0]; pipe(&p)
    let pid = try! Processes.spawn(fake, ["-c", "/dev/stdin"], env: [:], stdin: p[0], output: null)
    let cfg = request(user: "stubborn")!.engineConfig; _ = cfg.withCString { write(p[1], $0, strlen($0)) }; close(p[1]); usleep(300_000)
    j.save(.init(pid: pid, gateway: "192.0.2.1")); stat(work + "/run-recover/session.json", &st); check(st.st_mode & 0o777 == 0o600, "기록 파일 권한")
    j.recover(enginePath: fake, grace: 0.5) { routes.append($0) }
    var s: Int32 = 0; check(waitpid(pid, &s, WNOHANG) == pid, "남은 엔진 종료"); check(routes == ["192.0.2.1"] && j.load() == nil, "남은 경로 정리")
    j.save(.init(pid: getpid(), gateway: "x; rm")); routes = []; j.recover(enginePath: fake, grace: 0.1) { routes.append($0) }
    check(routes.isEmpty, "다른 프로세스와 이상한 경로는 건드리지 않음")
}
func testWidget() {
    let now = Date(), t = WidgetState.newToken()
    check(WidgetState.isToken(t) && t != WidgetState.newToken(), "위젯 요청 값")
    var s = WidgetState(phase: .connected, configured: true, connectedAt: now, updatedAt: now, token: t)
    check(s.display(now: now) == .connected(now), "위젯 연결됨")
    check(s.display(now: now.addingTimeInterval(170)) == .connected(now) && s.display(now: now.addingTimeInterval(200)) == .unknown, "앱 갱신이 멈추면 연결됨으로 두지 않음")
    s.updatedAt = .distantPast; check(s.display(now: now) == .appNotRunning, "앱 종료")
    s.updatedAt = now; s.phase = .disconnected; s.hasProblem = true; check(s.display(now: now) == .problem, "위젯 오류")
    s.configured = false; check(s.display(now: now) == .setup, "위젯 설정 필요")
    check(WidgetState.action(for: .connected(nil)) == .disconnect && WidgetState.action(for: .busy("")) == .disconnect && WidgetState.action(for: .appNotRunning) == .connect && WidgetState.action(for: .unknown) == .connect, "표시와 같은 방향의 요청")
    for a in [WidgetAction.connect, .disconnect] { check(WidgetState.action(from: s.url(a)!, token: t) == a, "위젯 요청 \(a)") }
    for u in ["levervpn://connect", "levervpn://connect?token=", "levervpn://connect?token=\(digest)", "levervpn://open?token=\(t)", "levervpn://connect/x?token=\(t)",
              "https://connect?token=\(t)", "levervpn://connect?token=\(t)&host=evil", "levervpn:connect?token=\(t)"] {
        check(WidgetState.action(from: URL(string: u)!, token: t) == nil, "잘못된 요청 거부")
    }
    let f = WidgetStateFile(directory: work + "/widget"); check(f.read() == nil, "상태 파일 없음")
    check(f.write(s) && f.write(s) && f.read()?.token == t, "상태 파일 쓰기와 읽기")
    var st = stat(); stat(f.path, &st); check(st.st_mode & 0o777 == 0o600, "상태 파일 권한")
    let keys = Set((try! JSONSerialization.jsonObject(with: FileManager.default.contents(atPath: f.path)!) as! [String: Any]).keys)
    check(keys.isSubset(of: ["phase", "hasProblem", "configured", "connectedAt", "updatedAt", "token"]), "상태 파일에 접속 정보 없음")
    FileManager.default.createFile(atPath: f.path, contents: Data("{}".utf8)); check(f.read() == nil, "깨진 상태 파일 무시")
}
func testTrust() {
    let other = String(repeating: "cd", count: 32), shown = CertificateTrust.display(digest)
    func t(_ received: String = "", system: Bool = false, risk: Bool = false) -> CertificateTrust { .init(found: digest, systemTrusted: system, received: received, acceptedRisk: risk) }
    check(!t().trusted && t().result == .undecided, "처음에는 신뢰하지 않음")
    check(t(risk: true).trusted, "비교 없이 신뢰는 따로 확인해야 함"); check(t(system: true).trusted, "macOS가 확인한 인증서")
    let colons = stride(from: 0, to: 64, by: 2).map { _ in "AB" }.joined(separator: ":")
    for s in [digest, digest.uppercased(), shown, "  \(shown)\n", colons, "SHA256 Fingerprint=" + colons, "SHA-256: " + digest] { check(t(s).result == .matched, "같은 지문 \(s.prefix(12))") }
    for s in [other, CertificateTrust.display(other)] { check(!t(s, system: true, risk: true).trusted && t(s).result == .mismatched, "다른 지문은 항상 거부") }
    for s in ["ab", String(digest.dropLast()), digest + "0", String(repeating: "가", count: 64), String(repeating: "ab", count: 20)] { check(!t(s, system: true, risk: true).trusted && t(s).result == .malformed, "형식이 틀린 지문 거부") }
    check(t(" \n").result == .undecided, "빈칸은 입력 안 한 것")
}
testValidation(); testSession(); testTrust(); testWidget(); testFiles(); testRunner(); testRecovery()
print("통과 \(passed), 실패 \(failed)"); exit(failed == 0 ? 0 : 1)
