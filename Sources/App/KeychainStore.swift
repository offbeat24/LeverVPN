import Foundation
import Security

struct Profile: Codable, Equatable { var host: String, port: Int, username: String, certificate: String }

/// 앱이 다른 사용자의 환경으로 열리면 Keychain과 설정을 엉뚱한 폴더에서 찾는다. 항상 실제 사용자의 홈 폴더를 쓰게 한다.
enum LaunchEnvironment {
    static func repair() {
        for k in ["SUDO_USER", "SUDO_UID", "SUDO_GID", "SUDO_COMMAND", "SUDO_HOME", "CFFIXED_USER_HOME"] { unsetenv(k) }
        guard let p = getpwuid(getuid()), let d = p.pointee.pw_dir else { return }
        setenv("HOME", d, 1)
    }
}

/// 잠깐 Keychain 창이 뜨지 않게 한다. 자리를 비운 사이 자동으로 다시 연결할 때 쓴다.
enum KeychainPrompt {
    static func without<T>(_ body: () throws -> T) rethrows -> T {
        SecKeychainSetUserInteractionAllowed(false)
        defer { SecKeychainSetUserInteractionAllowed(true) }
        return try body()
    }
}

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
        // 이전 버전이 만든 항목을 바꿀 수 없으면 사용자가 새로 입력한 값으로 교체한다.
        if s != errSecItemNotFound { guard s != errSecUserCanceled, SecItemDelete(query(account) as CFDictionary) == errSecSuccess else { throw Failure.keychainWrite } }
        var q = query(account); q[kSecValueData as String] = data; q[kSecAttrLabel as String] = "LeverVPN"
        guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else { throw Failure.keychainWrite }
    }

    func profile() throws -> Profile? { try read("profile").flatMap { try? JSONDecoder().decode(Profile.self, from: $0) } }
    func password() throws -> String? { try read("password").map { String(decoding: $0, as: UTF8.self) } }
    func save(_ p: Profile, password: String?) throws {
        if let password { try write("password", Data(password.utf8)) }
        try write("profile", JSONEncoder().encode(p))
    }
    func delete() { for a in ["profile", "password"] { SecItemDelete(query(a) as CFDictionary) } }
}
