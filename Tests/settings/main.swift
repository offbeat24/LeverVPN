import Combine
import Foundation

// 설정 저장 순서, Keychain 저장, 홈 폴더 복구를 화면 없이 시험한다. 사용법: settings <시험용 Keychain 이름>
var bad = 0
func ok(_ name: String, _ v: Bool) { print(v ? "통과" : "실패", name); if !v { bad += 1 } }
let a = String(repeating: "ab", count: 32), b = String(repeating: "cd", count: 32)
func cert(_ f: String, system: Bool = false) -> Result<ServerCertificate, Failure> { .success(.init(fingerprint: f, subject: "vpn.example.test", trustedBySystem: system)) }

MainActor.assumeIsolated {
    var probes = 0, saves: [(Profile, String?)] = [], reply = cert(a), hold: (() -> Void)?, failing = false, delayed = false
    @MainActor func form(_ p: Profile? = nil) -> SettingsForm {
        probes = 0; saves = []; failing = false; delayed = false
        return SettingsForm(profile: p, probe: { _, _, done in probes += 1; if delayed { hold = { done(reply) } } else { done(reply) } },
                            commit: { if failing { throw Failure.keychainWrite }; saves.append(($0, $1)) })
    }
    @MainActor func fill(_ f: SettingsForm) { f.host = "vpn.example.test"; f.port = "10443"; f.username = "user"; f.password = "pass" }
    let old = Profile(host: "vpn.example.test", port: 10443, username: "user", certificate: a)

    var f = form(); fill(f); f.save()
    ok("처음 보는 서버는 한 번 묻고 그 전에는 저장하지 않음", probes == 1 && f.question?.changed == false && saves.isEmpty)
    f.save(); ok("묻는 동안 다시 눌러도 반복하지 않음", probes == 1)
    f.answer(trust: true); ok("신뢰하면 저장", saves.count == 1 && saves[0].0.certificate == a && saves[0].1 == "pass" && f.saved && f.question == nil)
    f = form(); fill(f); f.save(); f.answer(trust: false); ok("취소하면 저장하지 않고 입력값 유지", saves.isEmpty && f.host == "vpn.example.test" && f.password == "pass")

    reply = cert(b, system: true); f = form(); fill(f); f.save(); ok("공인 인증서는 묻지 않음", f.question == nil && saves.first?.0.certificate == b)
    reply = cert(a); f = form(old); f.save(); ok("같은 서버는 묻지 않고 비밀번호도 다시 받지 않음", f.question == nil && saves.count == 1 && saves[0].1 == nil)
    reply = cert(b); f = form(old); f.save(); ok("바뀐 인증서는 경고하고 멈춤", f.question?.changed == true && saves.isEmpty)
    reply = .failure(.unreachable); f = form(old); f.password = "new"; f.save(); ok("서버에 닿지 않아도 등록한 지문은 그대로", saves.first?.0.certificate == a && saves.first?.1 == "new")
    f = form(); fill(f); f.save(); ok("처음인데 서버에 닿지 않으면 저장하지 않음", saves.isEmpty && f.message == Failure.unreachable.message)

    reply = cert(a); f = form(); fill(f); f.password = ""; f.save(); ok("비밀번호가 없으면 서버에 묻기 전에 알림", probes == 0 && f.message != nil)
    f = form(old); failing = true; f.password = "x"; f.save(); ok("저장 실패를 알리고 입력값 유지", !f.saved && f.message == Failure.keychainWrite.message && f.password == "x")
    failing = false; f.save(); ok("다시 저장하면 오류가 사라짐", f.saved && f.message != Failure.keychainWrite.message)

    // 확인하는 동안 입력칸을 지우거나 다시 그리게 하지 않는다.
    f = form(); fill(f); delayed = true; var changes = 0; let c = f.objectWillChange.sink { changes += 1 }
    f.save(); f.save(); f.save()
    ok("확인 중에 여러 번 눌러도 한 번만 확인", probes == 1 && f.saving)
    hold?(); ok("화면 갱신이 적고 입력값이 그대로", changes <= 5 && f.host == "vpn.example.test" && f.password == "pass" && f.question != nil); c.cancel()
}

// 업데이트 뒤 root의 홈 폴더로 열려도 이 사용자의 Keychain을 찾아야 한다.
let home = String(cString: getpwuid(getuid())!.pointee.pw_dir)
let store = KeychainStore(service: CommandLine.arguments[1])
setenv("HOME", "/var/root", 1); setenv("SUDO_USER", "root", 1)
LaunchEnvironment.repair()
ok("잘못된 홈 폴더 복구", String(cString: getenv("HOME")) == home && getenv("SUDO_USER") == nil)
let p = Profile(host: "vpn.example.test", port: 1, username: "u", certificate: a)
do {
    try store.save(p, password: "1"); try store.save(p, password: "2")
    ok("복구한 뒤 Keychain 저장과 교체", try store.profile() == p && store.password() == "2")
} catch { ok("복구한 뒤 Keychain 저장과 교체", false) }
store.delete(); ok("시험용 항목 삭제", (try? store.password()) == .some(nil))
exit(bad == 0 ? 0 : 1)
