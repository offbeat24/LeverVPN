import AppKit

/// 하루에 한 번 새 버전을 확인하고, 사용자가 누르면 내려받아 설치한다.
@MainActor final class UpdateController: ObservableObject {
    @Published private(set) var available: UpdateInfo?
    @Published private(set) var busy = false
    var onChange: () -> Void = {}
    var enabled: Bool { !UpdateConfig.publicKey.isEmpty }
    private var envelope = Data(), timer: Timer?
    private let client = UpdateClient(feed: UpdateConfig.feed, key: UpdateConfig.publicKey, installedBuild: Installer.build)

    func start() {
        guard enabled else { return }
        let tick: @MainActor () -> Void = { [weak self] in
            let last = Date(timeIntervalSince1970: UserDefaults.standard.double(forKey: "updateChecked"))
            if abs(last.timeIntervalSinceNow) > 86_400 { self?.check { _ in } }
        }
        tick(); timer = .scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in MainActor.assumeIsolated { tick() } }
    }

    /// 자동 확인이 실패하면 조용히 다음에 다시 확인한다. 직접 눌렀을 때만 결과를 알린다.
    func check(_ done: @escaping (UpdateError?) -> Void) {
        guard enabled, !busy else { return }
        busy = true
        Task {
            var failure: UpdateError?
            do { (available, envelope) = try await client.check() } catch { failure = error as? UpdateError ?? .download; if failure == .notNewer { available = nil } }
            if failure != .download { UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "updateChecked") }
            busy = false; onChange(); done(failure)
        }
    }

    func download(_ done: @escaping (Result<String, UpdateError>) -> Void) {
        guard let available, !busy else { return }
        busy = true; onChange()
        Task {
            let r: Result<String, UpdateError>
            do { r = .success(try await client.download(available, envelope: envelope)) } catch { r = .failure(error as? UpdateError ?? .download) }
            busy = false; onChange(); done(r)
        }
    }
}
