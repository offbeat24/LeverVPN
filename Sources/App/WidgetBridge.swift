import Foundation
import WidgetKit

/// 위젯에 상태를 알린다. 위젯은 도우미를 직접 부르지 않고 URL로 이 앱에만 요청한다.
@MainActor final class WidgetBridge {
    private let file: WidgetStateFile
    private var last: WidgetState
    private var timer: Timer?
    var token: String { last.token }

    init(file: WidgetStateFile = .standard) {
        self.file = file
        last = WidgetState(phase: .disconnected, updatedAt: Date(), token: file.read()?.token ?? WidgetState.newToken())
        timer = Timer.scheduledTimer(withTimeInterval: WidgetState.heartbeat, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.beat() }
        }
    }

    func update(_ model: AppModel) {
        var s = last
        s.phase = model.phase; s.reconnecting = model.reconnecting; s.hasProblem = model.problem != nil
        s.configured = model.profile != nil; s.connectedAt = model.status.connectedAt
        s.updatedAt = Date()
        last = s; publish()
    }

    /// 앱이 끝나면 연결도 끝나므로 바로 오래된 상태로 만든다.
    func appWillQuit() {
        timer?.invalidate()
        last.phase = .disconnected; last.connectedAt = nil; last.updatedAt = .distantPast
        publish()
    }

    private func beat() { last.updatedAt = Date(); file.write(last) }
    private func publish() { file.write(last); WidgetCenter.shared.reloadTimelines(ofKind: "status") }
}
