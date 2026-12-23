import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var host = ""
    @State private var port = "443"
    @State private var username = ""
    @State private var password = ""
    @State private var found: ServerCertificate?
    @State private var trust: CertificateTrust?
    @State private var checking = false
    @State private var message: String?
    @State private var saved = false

    private var trimmedHost: String { host.trimmingCharacters(in: .whitespaces) }
    /// 주소와 포트가 그대로면 이미 승인한 지문을 쓴다. 바뀌면 다시 확인해야 한다.
    private var keptCertificate: String? {
        guard let p = model.profile, p.host == trimmedHost, String(p.port) == port else { return nil }
        return p.certificate
    }
    private var certificate: String? { trust.map { $0.trusted ? $0.found : nil } ?? keptCertificate }

    var body: some View {
        Form {
            Section("VPN 서버") {
                TextField("주소", text: $host).onChange(of: host) { reset() }
                TextField("포트", text: $port).onChange(of: port) { reset() }
            }
            Section("서버 인증서") {
                if let trust {
                    CertificateTrustView(trust: Binding(get: { trust }, set: { self.trust = $0 }), subject: found?.subject ?? "-",
                                         changed: keptCertificate.map { $0 != trust.found } ?? false)
                } else if let keptCertificate {
                    Text("등록한 지문을 사용합니다. 서버의 지문이 다르면 비밀번호를 보내지 않고 접속을 멈춥니다.").foregroundStyle(.secondary)
                    Button("등록한 지문 복사") {
                        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(CertificateTrust.display(keptCertificate), forType: .string)
                    }
                } else {
                    Text("진짜 회사 서버인지 처음 한 번 확인합니다. 가짜 서버에 비밀번호를 보내지 않기 위해서입니다.").foregroundStyle(.secondary)
                }
                Button(checking ? "확인 중…" : "서버 인증서 확인") { check() }.disabled(checking || trimmedHost.isEmpty)
            }
            Section("계정") {
                TextField("아이디", text: $username)
                SecureField("비밀번호", text: $password, prompt: Text(model.profile == nil ? "" : "바꿀 때만 입력"))
                Text("접속 정보는 이 Mac의 Keychain에만 저장합니다.").font(.caption).foregroundStyle(.secondary)
            }
            Section("연결") {
                Toggle("연결 중 자동 잠자기 막기", isOn: $model.preventIdleSleep)
                Text("화면 꺼짐과 잠금은 막지 않습니다. 덮개를 닫으면 잠자기로 끊깁니다.").font(.caption).foregroundStyle(.secondary)
            }
            if let message { Text(message).foregroundStyle(saved ? Color.secondary : Color.red) }
            HStack {
                if model.profile != nil { Button("접속 정보 삭제", role: .destructive) { model.deleteProfile(); load(); message = nil } }
                Spacer()
                Button("저장") { save() }.keyboardShortcut(.defaultAction).disabled(certificate == nil)
            }
        }
        .formStyle(.grouped).frame(width: 460, height: 620).onAppear(perform: load)
    }

    private func load() {
        host = model.profile?.host ?? ""; port = model.profile.map { String($0.port) } ?? "443"
        username = model.profile?.username ?? ""; password = ""; reset()
    }
    private func reset() { found = nil; trust = nil; message = nil }

    private func check() {
        let h = trimmedHost, p = port
        guard let n = Int(p) else { message = "포트를 숫자로 입력하세요."; saved = false; return }
        reset(); checking = true
        CertificateProbe.fetch(host: h, port: n) { result in
            checking = false
            guard h == trimmedHost, p == port else { return }
            switch result {
            case .success(let c): found = c; trust = .init(found: c.fingerprint, systemTrusted: c.trustedBySystem)
            case .failure(let f): message = f.message; saved = false
            }
        }
    }

    private func save() {
        saved = false
        guard let certificate else { return }
        do {
            let secret = password.isEmpty ? (try model.store.password() ?? "") : password
            let r = try ConnectRequest(host: trimmedHost, port: Int(port) ?? 0, username: username, password: secret, certificate: certificate)
            try model.save(.init(host: r.host, port: r.port, username: r.username, certificate: r.certificate), password: password.isEmpty ? nil : password)
            load(); saved = true; message = "저장했습니다."
        } catch let p as ConnectRequest.Problem {
            message = switch p {
            case .host: "주소를 확인하세요. https:// 없이 이름이나 IP만 입력합니다."
            case .port: "포트는 1부터 65535 사이여야 합니다."
            case .username: "아이디를 확인하세요. 앞뒤 공백은 쓸 수 없습니다."
            case .password: "비밀번호를 확인하세요. 비어 있거나 앞뒤에 공백이 있으면 저장할 수 없습니다."
            case .certificate: "서버 인증서를 다시 확인하세요."
            }
        } catch { message = (error as? Failure ?? .keychain).message }
    }
}

/// 서버의 지문을 보여 주고 받은 지문과 비교한다.
struct CertificateTrustView: View {
    @Binding var trust: CertificateTrust
    let subject: String
    /// 이전에 등록한 지문과 다른지
    let changed: Bool
    @State private var confirming = false

    var body: some View {
        LabeledContent("이름", value: subject)
        LabeledContent("서버의 지문") { Text(CertificateTrust.display(trust.found)).font(.system(size: 10, design: .monospaced)).textSelection(.enabled) }
        if changed { Label("이전에 등록한 지문과 다릅니다. 회사가 인증서를 바꿨는지 먼저 확인하세요.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }
        TextField("받은 지문", text: $trust.received, prompt: Text("회사 담당자나 동료에게 받은 지문 붙여넣기"))
        switch trust.result {
        case .matched: Label("받은 지문과 같습니다. 저장할 수 있습니다.", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .mismatched: Label("받은 지문과 다릅니다. 가짜 서버일 수 있어 저장할 수 없습니다.", systemImage: "xmark.octagon.fill").foregroundStyle(.red)
        case .malformed: Label("SHA-256 지문은 숫자와 A~F로 된 64자입니다.", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
        case .system: Label("macOS가 주소와 발급 기관을 확인했습니다. 비교하지 않아도 됩니다.", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .undecided, .acceptedRisk:
            Toggle("비교하지 않고 이 서버를 신뢰", isOn: Binding(get: { trust.acceptedRisk }, set: { if $0 { confirming = true } else { trust.acceptedRisk = false } }))
                .alert("비교하지 않고 신뢰할까요?", isPresented: $confirming) {
                    Button("신뢰", role: .destructive) { trust.acceptedRisk = true }
                    Button("취소", role: .cancel) {}
                } message: { Text("가짜 서버라면 아이디와 비밀번호가 넘어갈 수 있습니다. 공용 와이파이에서는 하지 마세요.") }
            Text("비교하지 않으면 가짜 서버인지 알 수 없습니다.").font(.caption).foregroundStyle(.secondary)
        }
    }
}
