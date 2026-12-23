import Foundation

final class HelperService: NSObject, NSXPCListenerDelegate {
    private let runner: EngineRunner, client: AllowedClient
    private var connections: [NSXPCConnection] = []
    private weak var owner: NSXPCConnection?

    init(runner: EngineRunner, client: AllowedClient) {
        self.runner = runner; self.client = client
        super.init()
        runner.onChange = { [weak self] s in
            self?.connections.forEach { ($0.remoteObjectProxy as? HelperClientProtocol)?.statusChanged(s.data) }
        }
    }

    func listener(_ l: NSXPCListener, shouldAcceptNewConnection c: NSXPCConnection) -> Bool {
        guard c.effectiveUserIdentifier == client.uid else { return false }
        // 메시지마다 보낸 프로세스의 코드 서명을 확인한다. 맞지 않으면 연결이 무효가 된다.
        c.setCodeSigningRequirement(client.requirement)
        c.exportedInterface = NSXPCInterface(with: HelperProtocol.self)
        c.exportedObject = Endpoint(service: self, connection: c)
        c.remoteObjectInterface = NSXPCInterface(with: HelperClientProtocol.self)
        let gone: () -> Void = { [weak self, weak c] in
            guard let self else { return }
            self.runner.queue.async {
                self.connections.removeAll { $0 === c }
                // 연결을 시작한 앱이 사라지면 터널도 정리한다.
                if self.owner === c || self.owner == nil { self.owner = nil; self.runner.stop() }
            }
        }
        c.invalidationHandler = gone
        c.resume()
        return true
    }

    fileprivate func connect(_ make: () throws -> ConnectRequest, from c: NSXPCConnection?) -> Failure? {
        guard let c else { return .helperUnavailable }
        do {
            try runner.start(try make())
            owner = c
            return nil
        } catch let f as Failure { return f } catch { return .invalidInput }
    }

    final class Endpoint: NSObject, HelperProtocol {
        private weak var service: HelperService?
        private weak var connection: NSXPCConnection?
        init(service: HelperService, connection: NSXPCConnection) { self.service = service; self.connection = connection }

        func connect(host: String, port: Int, username: String, password: String, certificate: String, reply: @escaping (String?) -> Void) {
            guard let s = service else { return reply(Failure.helperUnavailable.rawValue) }
            s.runner.queue.async {
                reply(s.connect({ try ConnectRequest(host: host, port: port, username: username, password: password, certificate: certificate) },
                                from: self.connection)?.rawValue)
            }
        }
        func disconnect(reply: @escaping () -> Void) {
            guard let s = service else { return reply() }
            s.runner.queue.async { s.runner.stop(); reply() }
        }
        func status(reply: @escaping (Data, Int) -> Void) {
            guard let s = service else { return }
            s.runner.queue.async {
                // 서명 확인을 통과한 연결만 여기 도달하므로 이때부터 상태를 보낸다.
                if let c = self.connection, !s.connections.contains(where: { $0 === c }) { s.connections.append(c) }
                reply(s.runner.status.data, HelperInfo.version)
            }
        }
    }
}
