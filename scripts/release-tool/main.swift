import CryptoKit
import Foundation
import Security

// 업데이트 서명 도구. 개인키는 이 Mac의 Keychain에만 두고 출력하지 않는다.
// 사용법: release-tool keygen | export | import | public | sign <zip> <version> <build> <cdhash> <minOS> <출력 latest.json> | verify <latest.json> <zip>
let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.levervpn.update-signing", kSecAttrAccount: "ed25519"]
func die(_ m: String) -> Never { fputs("[중단] \(m)\n", stderr); exit(1) }

func load() -> Curve25519.Signing.PrivateKey? {
    #if TESTING
    return try? .init(rawRepresentation: Data(base64Encoded: ProcessInfo.processInfo.environment["LEVER_TEST_PRIVATE"]!)!)
    #else
    var r: CFTypeRef?
    let s = SecItemCopyMatching(query.merging([kSecReturnData: true]) { $1 } as CFDictionary, &r)
    if s == errSecItemNotFound { return nil }
    guard s == errSecSuccess, let d = r as? Data, let k = try? Curve25519.Signing.PrivateKey(rawRepresentation: d) else { die("Keychain에서 서명 키를 읽지 못했습니다.") }
    return k
    #endif
}

let a = CommandLine.arguments
switch a.dropFirst().first {
#if TESTING
case "testkey":
    let k = Curve25519.Signing.PrivateKey(); print(k.rawRepresentation.base64EncodedString(), k.publicKey.rawRepresentation.base64EncodedString())
#endif
case "keygen":
    guard load() == nil else { die("서명 키가 이미 있습니다. 새로 만들면 이미 설치된 앱이 업데이트를 받지 못합니다.") }
    let k = Curve25519.Signing.PrivateKey()
    let s = SecItemAdd(query.merging([kSecValueData: k.rawRepresentation, kSecAttrLabel: "LeverVPN 업데이트 서명 키"]) { $1 } as CFDictionary, nil)
    guard s == errSecSuccess else { die("Keychain에 저장하지 못했습니다(\(s)).") }
    print(k.publicKey.rawRepresentation.base64EncodedString())
case "export":
    // 백업용. 화면에 보이지 않게 파이프로만 내보낸다.
    guard isatty(1) == 0 else { die("scripts/backup-key.sh를 사용하세요.") }
    guard let k = load() else { die("서명 키가 없습니다.") }
    print(k.rawRepresentation.base64EncodedString())
case "import":
    guard isatty(0) == 0, let l = readLine(), let d = Data(base64Encoded: l), let k = try? Curve25519.Signing.PrivateKey(rawRepresentation: d) else { die("백업을 읽지 못했습니다. 암호를 확인하세요.") }
    guard UpdateConfig.publicKey == k.publicKey.rawRepresentation else { die("이 백업은 앱에 넣은 공개키와 짝이 맞지 않습니다.") }
    guard load() == nil else { die("서명 키가 이미 있습니다.") }
    let s = SecItemAdd(query.merging([kSecValueData: d, kSecAttrLabel: "LeverVPN 업데이트 서명 키"]) { $1 } as CFDictionary, nil)
    guard s == errSecSuccess else { die("Keychain에 저장하지 못했습니다(\(s)).") }
    print("서명 키를 되살렸습니다.")
case "public":
    guard let k = load() else { die("서명 키가 없습니다. scripts/update-key.sh를 먼저 실행하세요.") }
    print(k.publicKey.rawRepresentation.base64EncodedString())
case "sign" where a.count == 8:
    guard let k = load() else { die("서명 키가 없습니다. scripts/update-key.sh를 먼저 실행하세요.") }
    guard let zip = FileManager.default.contents(atPath: a[2]), let build = Int(a[4]) else { die("배포 파일을 읽지 못했습니다.") }
    let info = UpdateInfo(version: a[3], build: build, file: (a[2] as NSString).lastPathComponent, size: zip.count,
                          sha256: SHA256.hash(data: zip).map { String(format: "%02x", $0) }.joined(), cdhash: a[5], minOS: a[6])
    let e = JSONEncoder(); e.outputFormatting = .sortedKeys
    let payload = try e.encode(info), out = try e.encode(UpdateEnvelope(payload: payload, signature: k.signature(for: UpdateVerifier.context + payload)))
    // 앱과 같은 방법으로 다시 읽어 확인한 뒤 저장한다.
    guard (try? UpdateVerifier.info(out, key: k.publicKey.rawRepresentation, installedBuild: 0, os: .init(majorVersion: 999, minorVersion: 0, patchVersion: 0))) == info else { die("만든 업데이트 정보가 올바르지 않습니다.") }
    try out.write(to: URL(fileURLWithPath: a[7]))
case "verify" where a.count == 4:
    // 앱에 넣은 공개키만으로 확인한다. Keychain을 읽지 않는다.
    #if TESTING
    let key = Data(base64Encoded: ProcessInfo.processInfo.environment["LEVER_TEST_PUBLIC"]!)!
    #else
    let key = UpdateConfig.publicKey
    #endif
    guard let e = FileManager.default.contents(atPath: a[2]), let z = FileManager.default.contents(atPath: a[3]) else { die("파일을 읽지 못했습니다.") }
    do {
        let i = try UpdateVerifier.info(e, key: key, installedBuild: 0); try UpdateVerifier.check(archive: z, i)
        guard i.file == (a[3] as NSString).lastPathComponent else { throw UpdateError.badInfo }
        print("서명과 파일 확인: LeverVPN \(i.version) (빌드 \(i.build)), macOS \(i.minOS) 이상")
    } catch { die((error as? UpdateError)?.message ?? "확인하지 못했습니다.") }
default: die("사용법: release-tool keygen | export | import | public | sign <zip> <version> <build> <cdhash> <minOS> <출력>")
}
