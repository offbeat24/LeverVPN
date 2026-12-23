import CryptoKit
import Foundation
import Network
import Security

struct ServerCertificate: Equatable {
    let fingerprint: String, subject: String, trustedBySystem: Bool
    var display: String {
        stride(from: 0, to: 64, by: 4).map { i in
            let s = fingerprint.index(fingerprint.startIndex, offsetBy: i)
            return fingerprint[s..<fingerprint.index(s, offsetBy: 4)].uppercased()
        }.enumerated().map { $0.offset == 7 ? $0.element + "\n" : $0.element + " " }.joined().trimmingCharacters(in: .whitespaces)
    }
}

/// 서버 인증서만 읽고 연결을 거부한다. 계정 정보는 보내지 않는다.
enum CertificateProbe {
    static func fetch(host: String, port: Int, timeout: TimeInterval = 10, _ done: @escaping (Result<ServerCertificate, Failure>) -> Void) {
        guard ConnectRequest.isHost(host), let p = UInt16(exactly: port).flatMap(NWEndpoint.Port.init(rawValue:)) else { return done(.failure(.invalidInput)) }
        let queue = DispatchQueue(label: "com.levervpn.probe")
        var finished = false, connection: NWConnection?
        func finish(_ r: Result<ServerCertificate, Failure>) {
            guard !finished else { return }
            finished = true; connection?.cancel(); connection = nil
            DispatchQueue.main.async { done(r) }
        }
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, trust, complete in
            let t = sec_trust_copy_ref(trust).takeRetainedValue()
            if let leaf = (SecTrustCopyCertificateChain(t) as? [SecCertificate])?.first {
                let digest = SHA256.hash(data: SecCertificateCopyData(leaf) as Data).map { String(format: "%02x", $0) }.joined()
                finish(.success(.init(fingerprint: digest, subject: SecCertificateCopySubjectSummary(leaf) as String? ?? "-",
                                      trustedBySystem: SecTrustEvaluateWithError(t, nil))))
            } else { finish(.failure(.tls)) }
            complete(false)
        }, queue)
        let c = NWConnection(host: .init(host), port: p, using: .init(tls: tls))
        connection = c
        c.stateUpdateHandler = { state in
            switch state {
            case .failed(let e), .waiting(let e):
                if case .dns = e { finish(.failure(.dnsLookup)) } else if case .tls = e { finish(.failure(.tls)) } else { finish(.failure(.unreachable)) }
            default: break
            }
        }
        c.start(queue: queue)
        queue.asyncAfter(deadline: .now() + timeout) { finish(.failure(.unreachable)) }
    }
}
