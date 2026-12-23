import Foundation

enum HelperInfo {
    static let service = "com.levervpn.helper"
    static let version = 1
    static let directory = "/Library/PrivilegedHelperTools/com.levervpn"
}

@objc protocol HelperProtocol {
    /// 오류 코드(Failure.rawValue) 또는 nil
    func connect(host: String, port: Int, username: String, password: String, certificate: String,
                 reply: @escaping (String?) -> Void)
    func disconnect(reply: @escaping () -> Void)
    func status(reply: @escaping (Data, Int) -> Void)
}

@objc protocol HelperClientProtocol { func statusChanged(_ status: Data) }

extension VPNStatus {
    var data: Data { (try? JSONEncoder().encode(self)) ?? Data() }
    init?(data: Data) { guard let s = try? JSONDecoder().decode(Self.self, from: data) else { return nil }; self = s }
}
