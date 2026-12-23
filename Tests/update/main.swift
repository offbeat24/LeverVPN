import Foundation

// 사용법: update <latest.json 주소> <공개키> <설치된 빌드> [macOS 주 버전]. 결과나 오류 이름을 출력한다. "command <앱> <cdhash> <도구 폴더>"는 첫 설치 명령을 출력한다.
let a = CommandLine.arguments
if a[1] == "command" { print(Installer.setupCommand(app: a[2], cdhash: a[3], uid: getuid(), tools: a[4])); exit(0) }
Task {
    let c = UpdateClient(feed: URL(string: a[1])!, key: Data(base64Encoded: a[2])!, installedBuild: Int(a[3])!)
    do {
        let (i, e) = try await c.check()
        if a.count > 4 { _ = try UpdateVerifier.info(e, key: c.key, installedBuild: c.installedBuild, os: .init(majorVersion: Int(a[4])!, minorVersion: 0, patchVersion: 0)) }
        print(try await c.download(i, envelope: e))
    } catch { print((error as? UpdateError)?.rawValue ?? "\(error)") }
    exit(0)
}
dispatchMain()
