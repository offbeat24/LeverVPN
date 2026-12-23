import Foundation

/// 도우미와의 통신. 콜백은 모두 메인 스레드에서 부른다.
final class HelperClient: NSObject, HelperClientProtocol {
    var onStatus: (VPNStatus) -> Void = { _ in }
    var onLost: () -> Void = {}
    private let service: String, options: NSXPCConnection.Options
    private var connection: NSXPCConnection?

    init(service: String = HelperInfo.service, options: NSXPCConnection.Options = .privileged) {
        self.service = service; self.options = options
    }

    private func open() -> NSXPCConnection {
        if let connection { return connection }
        let c = NSXPCConnection(machServiceName: service, options: options)
        c.remoteObjectInterface = NSXPCInterface(with: HelperProtocol.self)
        c.exportedInterface = NSXPCInterface(with: HelperClientProtocol.self)
        c.exportedObject = self
        let lost: () -> Void = { [weak self, weak c] in
            DispatchQueue.main.async {
                guard let self, let c, self.connection === c else { return }
                self.connection = nil
                c.invalidate()
                self.onLost()
            }
        }
        c.interruptionHandler = lost; c.invalidationHandler = lost
        c.resume(); connection = c
        return c
    }

    private func proxy(_ failed: @escaping () -> Void) -> HelperProtocol? {
        open().remoteObjectProxyWithErrorHandler { _ in DispatchQueue.main.async(execute: failed) } as? HelperProtocol
    }

    /// 상태를 읽고 이후 변경 알림을 받는다. 도우미가 없거나 버전이 다르면 nil.
    func refresh(_ done: @escaping (VPNStatus?) -> Void) {
        proxy { done(nil) }?.status { data, version in
            DispatchQueue.main.async { done(version == HelperInfo.version ? VPNStatus(data: data) : nil) }
        }
    }

    func connect(_ r: ConnectRequest, _ done: @escaping (Failure?) -> Void) {
        proxy { done(.helperUnavailable) }?.connect(host: r.host, port: r.port, username: r.username, password: r.password, certificate: r.certificate) { code in
            DispatchQueue.main.async { done(code.map { Failure(rawValue: $0) ?? .helperUnavailable }) }
        }
    }

    func disconnect(_ done: @escaping () -> Void = {}) { proxy(done)?.disconnect { DispatchQueue.main.async(execute: done) } }

    func statusChanged(_ status: Data) {
        guard let s = VPNStatus(data: status) else { return }
        DispatchQueue.main.async { self.onStatus(s) }
    }
}
