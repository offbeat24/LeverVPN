import Foundation

// 시험용 XPC 호출자. 사용법: xpc-client <service> <username> <hold초>
let a = CommandLine.arguments
let c = HelperClient(service: a[1], options: [])
func out(_ s: String) { print(s); fflush(stdout) }
var holding = false
/// 연결된 뒤부터 시간을 잰다. 처음 실행하는 엔진은 뜨는 데 오래 걸릴 수 있다.
func finish(after s: Double) {
    guard !holding else { return }
    holding = true
    DispatchQueue.main.asyncAfter(deadline: .now() + s) { c.disconnect(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { exit(0) } }
}
c.onStatus = {
    out("status \($0.phase.rawValue) \($0.failure?.rawValue ?? "-")")
    if $0.phase == .connected || $0.failure != nil { finish(after: Double(a[3])!) }
}
c.onLost = { out("lost") }
c.refresh { s in
    out("refresh \(s?.phase.rawValue ?? "denied")")
    guard s != nil else { exit(3) }
    if a[2] == "-" { exit(0) }
    c.connect(try! ConnectRequest(host: "vpn.example.test", port: 443, username: a[2], password: "p", certificate: String(repeating: "ab", count: 32))) { out("reply \($0?.rawValue ?? "ok")") }
}
DispatchQueue.main.asyncAfter(deadline: .now() + 30) { exit(4) }
dispatchMain()
