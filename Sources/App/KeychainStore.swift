import Foundation
import Security

struct Profile: Codable, Equatable { var host: String, port: Int, username: String, certificate: String }

/// 주소와 아이디도 설정 파일에 남기지 않도록 비밀번호와 함께 로그인 Keychain에 둔다.
struct KeychainStore {
    var service = "com.levervpn.app"

    private func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }
    private func read(_ account: String) throws -> Data? {
        var q = query(account); q[kSecReturnData as String] = true
        var out: CFTypeRef?
        switch SecItemCopyMatching(q as CFDictionary, &out) {
        case errSecSuccess: return out as? Data
        case errSecItemNotFound: return nil
        default: throw Failure.keychain
        }
    }
    private func write(_ account: String, _ data: Data) throws {
        let s = SecItemUpdate(query(account) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if s == errSecSuccess { return }
        guard s == errSecItemNotFound else { throw Failure.keychain }
        var q = query(account); q[kSecValueData as String] = data; q[kSecAttrLabel as String] = "LeverVPN"
        guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else { throw Failure.keychain }
    }

    func profile() throws -> Profile? { try read("profile").flatMap { try? JSONDecoder().decode(Profile.self, from: $0) } }
    func password() throws -> String? { try read("password").map { String(decoding: $0, as: UTF8.self) } }
    func save(_ p: Profile, password: String?) throws {
        if let password { try write("password", Data(password.utf8)) }
        try write("profile", JSONEncoder().encode(p))
    }
    func delete() { for a in ["profile", "password"] { SecItemDelete(query(a) as CFDictionary) } }
}
