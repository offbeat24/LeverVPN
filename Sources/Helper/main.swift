import Foundation

// root LaunchDaemon. TESTING 빌드만 환경 변수로 위치를 바꿀 수 있다.
#if TESTING
let env = ProcessInfo.processInfo.environment
let directory = env["LEVER_TEST_DIR"]!, service = env["LEVER_TEST_SERVICE"]!, runDirectory = env["LEVER_TEST_RUN"]!
let expectedOwner = getuid()
let protectedRoot = directory
#else
let directory = HelperInfo.directory, service = HelperInfo.service, runDirectory = "/var/run/com.levervpn"
let expectedOwner: uid_t = 0
let protectedRoot = "/"
guard geteuid() == 0 else { exit(EX_NOPERM) }
#endif

umask(0o077)
signal(SIGPIPE, SIG_IGN)
var noCore = rlimit(rlim_cur: 0, rlim_max: 0); setrlimit(RLIMIT_CORE, &noCore)

let engine = directory + "/openfortivpn"
let files = ["openfortivpn", "libssl.4.dylib", "libcrypto.4.dylib", "openssl.cnf", "cert.pem", "client.json"].map { directory + "/" + $0 }
guard files.allSatisfy({ SecureFiles.isProtected($0, owner: expectedOwner, root: protectedRoot) }),
      let client = FileManager.default.contents(atPath: directory + "/client.json").flatMap(AllowedClient.init(data:)),
      let journal = try? SessionJournal(directory: runDirectory)
else { NSLog("LeverVPN helper: installation check failed"); exit(EX_CONFIG) }

#if TESTING
let deleteRoute: (String) -> Void = { ip in
    let f = fopen(runDirectory + "/deleted-routes", "a"); fputs(ip + "\n", f); fclose(f)
}
let otherVPN: () -> Bool = { false }
#else
let deleteRoute = Routes.deleteHost
let otherVPN: () -> Bool = { Processes.hasPPPInterface() || !Processes.named("openfortivpn").isEmpty }
#endif

journal.recover(enginePath: engine, deleteRoute: deleteRoute)

let runner = EngineRunner(
    options: .init(
        enginePath: engine,
        // Homebrew OpenSSL의 기본 설정 경로는 일반 사용자가 바꿀 수 있어 읽지 않게 한다.
        // 인증기관 목록은 비워 두어 등록한 지문으로만 서버를 믿는다.
        environment: ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C",
                      "OPENSSL_CONF": directory + "/openssl.cnf", "OPENSSL_MODULES": directory,
                      "SSL_CERT_FILE": directory + "/cert.pem", "SSL_CERT_DIR": "/var/empty"],
        otherVPNActive: otherVPN, deleteRoute: deleteRoute),
    journal: journal, queue: DispatchQueue(label: "com.levervpn.helper.engine"))

let delegate = HelperService(runner: runner, client: client)
let listener = NSXPCListener(machServiceName: service)
listener.delegate = delegate
listener.resume()

// 도우미가 정상적으로 내려갈 때는 터널을 먼저 정리한다.
signal(SIGTERM, SIG_IGN)
let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: runner.queue)
term.setEventHandler {
    if runner.status.phase == .disconnected { exit(0) }
    runner.onChange = { if $0.phase == .disconnected { exit(0) } }
    runner.stop()
}
term.resume()
dispatchMain()
