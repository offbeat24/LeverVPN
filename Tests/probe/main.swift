import Foundation
CertificateProbe.fetch(host: CommandLine.arguments[1], port: Int(CommandLine.arguments[2])!, timeout: 3) { r in
    switch r { case .success(let c): print(c.fingerprint, c.trustedBySystem); case .failure(let f): print(f.rawValue) }
    exit(0)
}
dispatchMain()
