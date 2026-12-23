import AppKit
import Security

/// 관리자 암호가 필요한 설치, 업데이트, 삭제. 암호는 macOS가 직접 묻고 앱은 볼 수 없다.
enum Installer {
    static let appPath = "/Applications/LeverVPN.app"
    static let build = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    /// 실행 중인 이 앱의 서명 값
    static let cdhash: String? = {
        var code: SecCode?, still: SecStaticCode?, info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code, SecCodeCopyStaticCode(code, [], &still) == errSecSuccess, let still,
              SecCodeCopySigningInformation(still, [], &info) == errSecSuccess,
              let d = (info as? [CFString: Any])?[kSecCodeInfoUnique] as? Data else { return nil }
        return d.map { String(format: "%02x", $0) }.joined()
    }()

    /// 도우미가 이 빌드와 이 사용자를 위해 설치돼 있는지
    static var ready: Bool {
        struct C: Codable { let cdhash: String, uid: uid_t }
        guard let c = FileManager.default.contents(atPath: HelperInfo.directory + "/client.json").flatMap({ try? JSONDecoder().decode(C.self, from: $0) }) else { return false }
        return c.cdhash == cdhash && c.uid == getuid()
    }
    static var inApplications: Bool { Bundle.main.bundlePath == appPath }

    /// 앱을 root 전용 폴더로 복사한 뒤, 실행 중인 앱과 서명 값이 같을 때만 그 복사본 안의 설치 스크립트를 실행한다.
    static func setupCommand(app: String, cdhash: String, uid: uid_t, tools: String = "/Library/PrivilegedHelperTools") -> String {
        """
        set -e; /bin/mkdir -p -m 755 \(q(tools)); S=$(/usr/bin/mktemp -d \(q(tools + "/.levervpn.XXXXXX"))); trap '/bin/rm -rf "$S"' EXIT; \
        /usr/bin/ditto --noextattr --norsrc --noqtn \(q(app)) "$S/LeverVPN.app"; /usr/sbin/chown -R root:wheel "$S"; \
        /usr/bin/codesign --verify --deep --strict -R \(q("=cdhash H\"\(cdhash)\"")) "$S/LeverVPN.app"; \
        /bin/zsh -f "$S/LeverVPN.app/Contents/Resources/Components/setup.sh" \(uid)
        """
    }
    static func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    enum Outcome { case done, cancelled, failed(String) }

    @MainActor static func setup() -> Outcome {
        guard let cdhash else { return .failed("앱 서명을 읽지 못했습니다.") }
        return admin(setupCommand(app: Bundle.main.bundlePath, cdhash: cdhash, uid: getuid()))
    }
    /// 확인과 준비가 끝나면 돌아온다. 그다음 앱을 종료하면 설치가 이어지고 새 앱이 열린다.
    @MainActor static func update(_ directory: String) -> Outcome {
        admin([HelperInfo.directory + "/levervpn-setup", "update", q(directory), "\(getuid())", "\(getpid())"].joined(separator: " "))
    }
    @MainActor static func uninstall() -> Outcome {
        admin("/bin/zsh -f \(HelperInfo.directory)/uninstall.sh \(getuid()) \(getpid()) >/dev/null 2>&1 </dev/null &")
    }

    @MainActor private static func admin(_ command: String) -> Outcome {
        let text = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        var e: NSDictionary?
        NSAppleScript(source: "do shell script \"\(text)\" with administrator privileges")?.executeAndReturnError(&e)
        guard let e else { return .done }
        if e[NSAppleScript.errorNumber] as? Int == -128 { return .cancelled }
        let m = e[NSAppleScript.errorMessage] as? String ?? ""
        if let c = m.range(of: "levervpn:").flatMap({ UpdateError(rawValue: m[$0.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)) }) { return .failed(c.message) }
        return .failed(m.isEmpty ? "설치하지 못했습니다." : m)
    }

    /// 마지막 업데이트 결과를 한 번만 돌려준다.
    static func takeUpdateResult() -> (ok: Bool, text: String)? {
        struct R: Codable { let ok: Bool, version: String, message: String }
        let path = HelperInfo.directory + "/last-update.json", d = UserDefaults.standard
        guard let m = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date, m.timeIntervalSince1970 != d.double(forKey: "updateResultSeen"),
              let r = FileManager.default.contents(atPath: path).flatMap({ try? JSONDecoder().decode(R.self, from: $0) }) else { return nil }
        d.set(m.timeIntervalSince1970, forKey: "updateResultSeen")
        return r.ok ? (true, "LeverVPN \(r.version)(으)로 업데이트했습니다.") : (false, r.message + " 이전 버전을 그대로 씁니다.")
    }
}
