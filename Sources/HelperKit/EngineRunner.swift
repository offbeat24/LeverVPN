import Foundation

/// 엔진 하나를 실행하고 감시한다. 모든 상태는 queue에서만 바꾼다.
final class EngineRunner {
    struct Options {
        var enginePath: String
        var environment: [String: String]
        var connectTimeout: TimeInterval = 60
        var stopTimeout: TimeInterval = 10
        var otherVPNActive: () -> Bool
        var deleteRoute: (String) -> Void
    }

    let queue: DispatchQueue
    private let options: Options, journal: SessionJournal
    var onChange: (VPNStatus) -> Void = { _ in }
    private(set) var status = VPNStatus() { didSet { if status != oldValue { onChange(status) } } }

    private var session: EngineSession?
    private var pid: pid_t = 0
    private var exitSource: DispatchSourceProcess?, readSource: DispatchSourceRead?
    private var buffer = Data()
    private var timer: DispatchWorkItem?
    private var generation = 0

    init(options: Options, journal: SessionJournal, queue: DispatchQueue) {
        self.options = options; self.journal = journal; self.queue = queue
    }

    func start(_ request: ConnectRequest) throws {
        guard session == nil else { throw Failure.otherVPN }
        guard !options.otherVPNActive() else { throw Failure.otherVPN }
        var input: [Int32] = [0, 0], output: [Int32] = [0, 0]
        guard pipe(&input) == 0 else { throw Failure.installation }
        guard pipe(&output) == 0 else { input.forEach { close($0) }; throw Failure.installation }
        do {
            pid = try Processes.spawn(options.enginePath, ["-c", "/dev/stdin"], env: options.environment, stdin: input[0], output: output[1])
        } catch { (input + output).forEach { close($0) }; throw error }
        close(input[0]); close(output[1])
        journal.save(.init(pid: pid, gateway: nil))
        // 설정은 파이프 버퍼보다 훨씬 작아 막히지 않는다.
        var config = Array(request.engineConfig.utf8)
        _ = config.withUnsafeBytes { write(input[1], $0.baseAddress, $0.count) }
        _ = config.withUnsafeMutableBytes { memset_s($0.baseAddress!, $0.count, 0, $0.count) }
        close(input[1])

        generation += 1; buffer = Data(); session = EngineSession(); status = session!.status
        let fd = output[0]
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        let read = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        read.setEventHandler { [weak self] in self?.drain(fd) }
        read.setCancelHandler { close(fd) }
        readSource = read; read.resume()
        let exit = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: queue)
        exit.setEventHandler { [weak self] in self?.finish(fd) }
        exitSource = exit; exit.resume()
        after(options.connectTimeout) { $0.stop(because: .timeout) }
    }

    func stop(because failure: Failure? = nil) {
        guard session != nil, session!.status.phase != .disconnecting else { return }
        session!.requestStop(because: failure); status = session!.status
        kill(pid, SIGTERM)
        after(options.stopTimeout) { kill($0.pid, SIGKILL) }
    }

    private func after(_ seconds: TimeInterval, _ body: @escaping (EngineRunner) -> Void) {
        timer?.cancel()
        let g = generation
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.generation == g, self.session != nil else { return }
            body(self)
        }
        timer = item; queue.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    private func drain(_ fd: Int32) {
        var chunk = [UInt8](repeating: 0, count: 8192)
        while true {
            let n = read(fd, &chunk, chunk.count)
            if n > 0 { buffer.append(contentsOf: chunk[0..<n]) } else {
                if n == 0 { readSource?.cancel(); readSource = nil }
                break
            }
        }
        while let nl = buffer.firstIndex(of: 10) {
            let line = String(decoding: buffer[buffer.startIndex..<nl], as: UTF8.self)
            buffer.removeSubrange(buffer.startIndex...nl)
            handle(line)
        }
        if buffer.count > 65536 { buffer.removeAll() }
    }

    private func handle(_ line: String) {
        guard session != nil else { return }
        let route = session!.gatewayRoute, phase = session!.status.phase
        session!.consume(line)
        if session!.gatewayRoute != route { journal.save(.init(pid: pid, gateway: session!.gatewayRoute)) }
        if phase == .connecting, session!.status.phase == .connected { timer?.cancel() }
        status = session!.status
    }

    private func finish(_ fd: Int32) {
        if readSource != nil { drain(fd) }
        var st: Int32 = 0; waitpid(pid, &st, 0)
        guard var s = session else { return }
        timer?.cancel(); readSource?.cancel(); readSource = nil; exitSource?.cancel(); exitSource = nil
        // 엔진이 스스로 지웠으면 아무 일도 하지 않는다. 강제 종료됐을 때 남은 서버 경로를 지운다.
        if let g = s.gatewayRoute { options.deleteRoute(g) }
        journal.clear()
        s.exited(); session = nil; pid = 0
        status = s.status
    }
}
