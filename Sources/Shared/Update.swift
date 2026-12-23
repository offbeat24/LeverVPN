import CryptoKit
import Foundation

/// 업데이트를 받는 곳과 믿는 서명 키. 바꿀 때는 여기만 고친다. 키가 비어 있으면 업데이트 기능이 꺼진다.
enum UpdateConfig {
    #if LOCAL_UPDATE_TEST
    /// 이 Mac 안에서만 하는 업데이트 시험용. 배포 빌드에는 들어가지 않는다.
    static let feed = URL(string: "http://localhost:8123/latest.json")!
    #else
    static let feed = URL(string: "https://github.com/offbeat24/LeverVPN/releases/latest/download/latest.json")!
    #endif
    /// scripts/update-key.sh가 만든 Ed25519 공개키(base64)
    static let publicKey = Data(base64Encoded: "xHvZrNIQXgVV3APwTudSjU94pg0OYKdYzn/GzV90BCs=") ?? Data()
}

/// 서명된 새 버전 정보
struct UpdateInfo: Codable, Equatable {
    let version: String, build: Int, file: String, size: Int, sha256: String, cdhash: String, minOS: String
}

/// latest.json. payload는 UpdateInfo의 JSON 원문이고 signature는 그 원문의 서명이다.
struct UpdateEnvelope: Codable { let payload: Data, signature: Data }

enum UpdateError: String, Error {
    case download, badSignature, badInfo, badArchive, notNewer, unsupportedOS, install
    var message: String {
        switch self {
        case .download: "업데이트를 내려받지 못했습니다. 인터넷 연결을 확인하고 다시 시도하세요."
        case .badSignature: "업데이트의 서명이 올바르지 않아 설치하지 않았습니다."
        case .badInfo: "업데이트 정보를 읽을 수 없습니다."
        case .badArchive: "내려받은 파일이 올바르지 않아 설치하지 않았습니다."
        case .notNewer: "이미 최신 버전입니다."
        case .unsupportedOS: "새 버전은 이 macOS에서 쓸 수 없습니다."
        case .install: "업데이트를 설치하지 못했습니다."
        }
    }
}

enum UpdateVerifier {
    static let maxInfo = 64 * 1024, maxArchive = 200 * 1024 * 1024
    /// 같은 키로 만든 다른 서명을 가져다 쓸 수 없게 앞에 붙인다.
    static let context = Data("LeverVPN update v1\n".utf8)

    static func isHex(_ s: String, _ n: Int) -> Bool { s.utf8.count == n && s.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) } }

    /// 서명을 먼저 확인하고 내용을 읽는다. 설치된 것보다 새 빌드가 아니면 거부한다.
    static func info(_ data: Data, key: Data, installedBuild: Int, os: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) throws -> UpdateInfo {
        guard data.count <= maxInfo, let e = try? JSONDecoder().decode(UpdateEnvelope.self, from: data) else { throw UpdateError.badInfo }
        guard let k = try? Curve25519.Signing.PublicKey(rawRepresentation: key), k.isValidSignature(e.signature, for: context + e.payload) else { throw UpdateError.badSignature }
        guard let i = try? JSONDecoder().decode(UpdateInfo.self, from: e.payload),
              i.version.range(of: #"^\d{1,4}(\.\d{1,4}){1,3}$"#, options: .regularExpression) != nil,
              i.file == "LeverVPN-\(i.version).zip", (1...maxArchive).contains(i.size), isHex(i.sha256, 64), isHex(i.cdhash, 40) else { throw UpdateError.badInfo }
        guard i.build > installedBuild else { throw UpdateError.notNewer }
        let need = i.minOS.split(separator: ".").map { Int($0) }
        guard !need.isEmpty, need.count <= 3, need.allSatisfy({ $0 != nil }) else { throw UpdateError.badInfo }
        let n = need.map { $0! } + [0, 0], have = [os.majorVersion, os.minorVersion, os.patchVersion]
        guard !have.lexicographicallyPrecedes(n.prefix(3)) else { throw UpdateError.unsupportedOS }
        return i
    }

    static func check(archive: Data, _ i: UpdateInfo) throws {
        guard archive.count == i.size, SHA256.hash(data: archive).map({ String(format: "%02x", $0) }).joined() == i.sha256 else { throw UpdateError.badArchive }
    }
}

/// 새 버전 확인과 내려받기. 버전이나 기기 정보, 쿠키를 보내지 않는다.
struct UpdateClient {
    let feed: URL, key: Data, installedBuild: Int

    private func fetch(_ url: URL, limit: Int) async throws -> Data {
        let c = URLSessionConfiguration.ephemeral
        c.httpAdditionalHeaders = ["User-Agent": "LeverVPN"]; c.httpShouldSetCookies = false; c.urlCache = nil
        c.timeoutIntervalForRequest = 20; c.timeoutIntervalForResource = 600
        let s = URLSession(configuration: c); defer { s.finishTasksAndInvalidate() }
        do {
            let (f, r) = try await s.download(from: url); defer { try? FileManager.default.removeItem(at: f) }
            guard (r as? HTTPURLResponse)?.statusCode == 200, let n = try f.resourceValues(forKeys: [.fileSizeKey]).fileSize, n <= limit else { throw UpdateError.download }
            return try Data(contentsOf: f)
        } catch { throw UpdateError.download }
    }

    func check() async throws -> (UpdateInfo, Data) {
        let d = try await fetch(feed, limit: UpdateVerifier.maxInfo)
        return (try UpdateVerifier.info(d, key: key, installedBuild: installedBuild), d)
    }

    /// 확인을 통과한 파일만 새 폴더에 저장하고 폴더 경로를 돌려준다. 설치할 때 root가 다시 확인한다.
    func download(_ i: UpdateInfo, envelope: Data) async throws -> String {
        let a = try await fetch(feed.deletingLastPathComponent().appendingPathComponent(i.file), limit: UpdateVerifier.maxArchive)
        try UpdateVerifier.check(archive: a, i)
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("levervpn-update-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        try envelope.write(to: d.appendingPathComponent("latest.json")); try a.write(to: d.appendingPathComponent("update.zip"))
        return d.path
    }
}
