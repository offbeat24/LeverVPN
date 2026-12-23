import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @StateObject private var form: SettingsForm

    init(model: AppModel) {
        self.model = model
        _form = StateObject(wrappedValue: SettingsForm(profile: model.profile) { [weak model] in try model?.save($0, password: $1) })
    }

    var body: some View {
        Form {
            Section("VPN 서버") {
                TextField("주소", text: $form.host)
                TextField("포트", text: $form.port)
            }
            Section("계정") {
                TextField("아이디", text: $form.username)
                SecureField("비밀번호", text: $form.password, prompt: Text(form.isNew ? "" : "바꿀 때만 입력"))
                Text("접속 정보는 이 Mac의 Keychain에만 저장합니다.").font(.caption).foregroundStyle(.secondary)
            }
            Section("연결") {
                Toggle("연결 중 자동 잠자기 막기", isOn: $model.preventIdleSleep)
                Text("화면 꺼짐과 잠금은 막지 않습니다. 덮개를 닫으면 잠자기로 끊깁니다.").font(.caption).foregroundStyle(.secondary)
            }
            // 문구가 바뀌어도 창의 배치가 움직이지 않게 자리를 항상 둔다.
            Text(form.message ?? " ").foregroundStyle(form.saved ? Color.secondary : Color.red).lineLimit(2, reservesSpace: true)
            HStack {
                if model.profile != nil { Button("접속 정보 삭제", role: .destructive) { model.deleteProfile(); form.load(nil) } }
                Spacer()
                Button(form.saving ? "서버 확인 중…" : "저장") { form.save() }.keyboardShortcut(.defaultAction).disabled(form.saving)
            }
        }
        .formStyle(.grouped).frame(width: 460, height: 520)
        .sheet(item: $form.question) { q in TrustSheet(question: q) { form.answer(trust: $0) } }
    }
}

/// 처음 보는 서버일 때 한 번만 묻는다.
struct TrustSheet: View {
    let question: TrustQuestion
    let answer: (Bool) -> Void
    @State var details = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(question.changed ? "서버 인증서가 바뀌었습니다" : "이 서버를 신뢰할까요?", systemImage: question.changed ? "exclamationmark.triangle.fill" : "lock.shield")
                .font(.headline).foregroundStyle(question.changed ? Color.red : Color.primary)
            Text(question.changed ? "회사가 인증서를 바꿨다고 확인한 경우에만 계속하세요. 가짜 서버라면 비밀번호가 넘어갈 수 있습니다."
                                  : "처음 연결하는 서버입니다. 회사나 집처럼 믿을 수 있는 네트워크에서 계속하세요.")
                .fixedSize(horizontal: false, vertical: true)
            DisclosureGroup("자세히 보기", isExpanded: $details) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("인증서 이름: " + question.certificate.subject)
                    Text("SHA-256 지문")
                    Text(question.certificate.display).font(.system(size: 11, design: .monospaced))
                }
                .font(.caption).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
            }
            HStack {
                Spacer()
                if question.changed {
                    Button("신뢰하고 계속", role: .destructive) { answer(true) }
                    Button("취소") { answer(false) }.keyboardShortcut(.defaultAction)
                } else {
                    Button("취소") { answer(false) }.keyboardShortcut(.cancelAction)
                    Button("신뢰하고 계속") { answer(true) }.keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20).frame(width: 400)
    }
}
