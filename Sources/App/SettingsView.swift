import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var host = ""
    @State private var port = "443"
    @State private var username = ""
    @State private var password = ""
    @State private var found: ServerCertificate?
    @State private var approved = false
    @State private var checking = false
    @State private var message: String?
    @State private var saved = false

    private var trimmedHost: String { host.trimmingCharacters(in: .whitespaces) }
    /// 주소와 포트가 그대로면 이미 승인한 지문을 쓴다. 바뀌면 다시 확인해야 한다.
    private var keptCertificate: String? {
        guard let p = model.profile, p.host == trimmedHost, String(p.port) == port else { return nil }
        return p.certificate
    }
    private var certificate: String? { found != nil ? (approved ? found?.fingerprint : nil) : keptCertificate }

    var body: some View {
        Form {
            Section("VPN 서버") {
                TextField("주소", text: $host).onChange(of: host) { reset() }
                TextField("포트", text: $port).onChange(of: port) { reset() }
            }
            Section("서버 인증서") {
                if let found {
                    LabeledContent("이름", value: found.subject)
                    LabeledContent("SHA-256 지문") { Text(found.display).font(.system(.caption, design: .monospaced)).textSelection(.enabled) }
                    if let kept = keptCertificate, kept != found.fingerprint {
                        Text("이전에 등록한 지문과 다릅니다. 이유를 확인하기 전에는 신뢰하지 마세요.").foregroundStyle(.red)
                    } else if !found.trustedBySystem {
                        Text("macOS가 확인할 수 없는 인증서입니다. 회사 담당자에게 지문을 확인하는 것이 가장 안전합니다.").foregroundStyle(.secondary)
                    }
                    Toggle("이 지문의 서버를 신뢰합니다", isOn: $approved)
                } else {
                    Text(keptCertificate == nil ? "저장하기 전에 서버 인증서를 확인해야 합니다." : "등록한 지문을 사용합니다. 서버의 지문이 다르면 접속하지 않습니다.")
                        .foregroundStyle(.secondary)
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
    private func reset() { found = nil; approved = false; message = nil }

    private func check() {
        let h = trimmedHost, p = port
        guard let n = Int(p) else { message = "포트를 숫자로 입력하세요."; saved = false; return }
        reset(); checking = true
        CertificateProbe.fetch(host: h, port: n) { result in
            checking = false
            guard h == trimmedHost, p == port else { return }
            switch result {
            case .success(let c): found = c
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
