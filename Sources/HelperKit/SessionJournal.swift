import Foundation

/// 도우미가 강제 종료돼도 다음 실행 때 남은 엔진과 서버 경로를 정리하기 위한 기록.
/// 도우미 소유자만 읽을 수 있고 연결이 끝나면 지운다. 재부팅하면 사라지는 위치에 둔다.
final class SessionJournal {
    struct Entry: Codable, Equatable { var pid: pid_t; var gateway: String? }
    let directory: String
    private var file: String { directory + "/session.json" }

    init(directory: String) throws {
        self.directory = directory
        if mkdir(directory, 0o700) != 0 && errno != EEXIST { throw Failure.installation }
        var st = stat()
        guard lstat(directory, &st) == 0, st.st_mode & S_IFMT == S_IFDIR, st.st_uid == geteuid(),
              chmod(directory, 0o700) == 0 else { throw Failure.installation }
    }

    func save(_ e: Entry) {
        guard let d = try? JSONEncoder().encode(e) else { return }
        let tmp = file + ".new"; unlink(tmp)
        let fd = open(tmp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { return }
        let ok = d.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) } == d.count
        close(fd)
        if ok { rename(tmp, file) } else { unlink(tmp) }
    }
    func load() -> Entry? { FileManager.default.contents(atPath: file).flatMap { try? JSONDecoder().decode(Entry.self, from: $0) } }
    func clear() { unlink(file) }

    /// 이전 도우미가 남긴 엔진을 끝내고 서버 경로를 지운다.
    func recover(enginePath: String, grace: TimeInterval = 10, deleteRoute: (String) -> Void) {
        guard let e = load() else { return }
        func alive() -> Bool { e.pid > 1 && Processes.path(of: e.pid) == enginePath }
        if alive() {
            kill(e.pid, SIGTERM)
            let end = Date().addingTimeInterval(grace)
            while alive(), Date() < end { usleep(100_000) }
            if alive() { kill(e.pid, SIGKILL); usleep(300_000) }
        }
        if let g = e.gateway, EngineSession.isIPv4(g) { deleteRoute(g) }
        clear()
    }
}

enum Routes {
    static func deleteHost(_ ip: String) {
        guard EngineSession.isIPv4(ip), Processes.named("openfortivpn").isEmpty else { return }
        let null = open("/dev/null", O_RDWR); defer { close(null) }
        guard let pid = try? Processes.spawn("/sbin/route", ["-n", "delete", "-host", ip], env: [:], stdin: null, output: null) else { return }
        var st: Int32 = 0; waitpid(pid, &st, 0)
    }
}
