import Foundation

/// 처음 보는 서버를 믿을지 묻는 내용
struct TrustQuestion: Identifiable, Equatable {
    let certificate: ServerCertificate
    /// 이전에 등록한 지문과 다른지
    let changed: Bool
    var id: String { certificate.fingerprint }
}

/// 설정 창의 입력값과 저장 순서. 저장을 누르면 서버 인증서를 한 번 가져오고, 필요할 때만 한 번 묻는다.
@MainActor final class SettingsForm: ObservableObject {
    typealias Probe = (String, Int, @escaping (Result<ServerCertificate, Failure>) -> Void) -> Void

    @Published var host = ""
    @Published var port = "443"
    @Published var username = ""
    @Published var password = ""
    @Published var question: TrustQuestion?
    @Published private(set) var saving = false
    @Published private(set) var message: String?
    @Published private(set) var saved = false

    private let probe: Probe, commit: (Profile, String?) throws -> Void
    private var current: Profile?
    private var waiting: (profile: Profile, password: String?)?
    private static let noCertificate = String(repeating: "0", count: 64)

    init(profile: Profile?, probe: @escaping Probe = { CertificateProbe.fetch(host: $0, port: $1, $2) }, commit: @escaping (Profile, String?) throws -> Void) {
        self.probe = probe; self.commit = commit
        load(profile)
    }

    var isNew: Bool { current == nil }

    /// 입력하던 내용이 있으면 그대로 두고, 없으면 저장된 내용으로 새로 연다.
    func reopen(_ p: Profile?) { if !edited, !saving, question == nil { load(p) } }
    private var edited: Bool {
        host != current?.host ?? "" || port != current.map { String($0.port) } ?? "443" || username != current?.username ?? "" || !password.isEmpty
    }

    func load(_ p: Profile?) {
        current = p; host = p?.host ?? ""; port = p.map { String($0.port) } ?? "443"; username = p?.username ?? ""; password = ""
        message = nil; saved = false; question = nil; waiting = nil
    }

    func save() {
        guard !saving, question == nil else { return }
        saved = false; message = nil
        // 저장된 접속 정보가 있으면 비밀번호는 바꿀 때만 받는다. 확인하려고 Keychain을 읽지 않는다.
        if password.isEmpty, current == nil { message = "비밀번호를 입력하세요."; return }
        let r: ConnectRequest
        do {
            r = try ConnectRequest(host: host.trimmingCharacters(in: .whitespaces), port: Int(port) ?? 0, username: username,
                                   password: password.isEmpty ? "-" : password, certificate: Self.noCertificate)
        } catch { message = Self.text(error); return }
        let kept = current.flatMap { $0.host == r.host && $0.port == r.port ? $0.certificate : nil }
        let p = Profile(host: r.host, port: r.port, username: r.username, certificate: Self.noCertificate), secret = password.isEmpty ? nil : password
        saving = true
        probe(r.host, r.port) { [weak self] result in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.saving = false
                switch result {
                case .success(let c) where c.trustedBySystem || c.fingerprint == kept: self.finish(p, secret, c.fingerprint)
                case .success(let c): self.waiting = (p, secret); self.question = .init(certificate: c, changed: kept != nil)
                case .failure(let f):
                    // 서버에 닿지 않아도 이미 믿는 서버의 아이디나 비밀번호는 바꿀 수 있다.
                    if let kept { self.finish(p, secret, kept) } else { self.message = f.message }
                }
            }
        }
    }

    func answer(trust: Bool) {
        guard let q = question, let w = waiting else { return }
        question = nil; waiting = nil
        if trust { finish(w.profile, w.password, q.certificate.fingerprint) } else { message = "서버를 신뢰하지 않아 저장하지 않았습니다." }
    }

    private func finish(_ p: Profile, _ secret: String?, _ certificate: String) {
        var p = p; p.certificate = certificate
        do { try commit(p, secret) } catch { message = Self.text(error); return }
        load(p); saved = true; message = "저장했습니다. 메뉴바나 위젯의 스위치를 누르면 연결됩니다."
    }

    private static func text(_ e: Error) -> String {
        switch e as? ConnectRequest.Problem {
        case .host: "주소를 확인하세요. https:// 없이 이름이나 IP만 입력합니다."
        case .port: "포트는 1부터 65535 사이여야 합니다."
        case .username: "아이디를 확인하세요. 앞뒤 공백은 쓸 수 없습니다."
        case .password: "비밀번호를 확인하세요. 앞뒤에 공백이 있으면 저장할 수 없습니다."
        case .certificate: "서버 인증서를 읽지 못했습니다. 다시 시도하세요."
        case nil: (e as? Failure ?? .keychainWrite).message
        }
    }
}
