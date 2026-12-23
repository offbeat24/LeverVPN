import Foundation

// root로 실행되는 업데이트 설치 도구. 설치된 뒤에는 root만 바꿀 수 있는 폴더에 있다.
// 사용법: levervpn-setup update <내려받은 폴더> <uid> <앱 pid>
// 넘겨받은 폴더는 믿지 않는다. 내용을 메모리로 읽어 서명을 확인하고, 확인한 내용만 root 전용 폴더에 쓴다.
#if TESTING
let env = ProcessInfo.processInfo.environment
let root = env["LEVER_TEST_ROOT"]!, key = Data(base64Encoded: env["LEVER_TEST_PUBLIC"]!)!
#else
let root = "", key = UpdateConfig.publicKey
guard geteuid() == 0 else { exit(EX_NOPERM) }
#endif
let tools = root + "/Library/PrivilegedHelperTools"
var stage: String?

func fail(_ e: UpdateError) -> Never {
    if let stage { try? FileManager.default.removeItem(atPath: stage) }
    fputs("levervpn:" + e.rawValue + "\n", stderr); exit(1)
}
func read(_ path: String, limit: Int) -> Data {
    let fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK); guard fd >= 0 else { fail(.badArchive) }
    var st = stat(); guard fstat(fd, &st) == 0, st.st_mode & S_IFMT == S_IFREG, st.st_size <= limit else { fail(.badArchive) }
    let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    guard let d = try? h.read(upToCount: limit + 1), d.count <= limit else { fail(.badArchive) }
    return d
}
func run(_ args: [String]) -> Bool {
    let p = Process(); p.executableURL = URL(fileURLWithPath: args[0]); p.arguments = Array(args.dropFirst())
    p.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
    p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return false }
    p.waitUntilExit(); return p.terminationStatus == 0
}

let a = CommandLine.arguments
guard a.count == 5, a[1] == "update", let uid = UInt32(a[3]), uid >= 500, let pid = Int32(a[4]), pid > 1 else { exit(EX_USAGE) }
umask(0o077)
// 지금 설치된 빌드 번호는 root가 적어 둔 파일에서 읽는다.
struct Installed: Codable { let build: Int }
guard let installed = FileManager.default.contents(atPath: tools + "/com.levervpn/client.json").flatMap({ try? JSONDecoder().decode(Installed.self, from: $0) }) else { fail(.install) }

let info: UpdateInfo
do {
    info = try UpdateVerifier.info(read(a[2] + "/latest.json", limit: UpdateVerifier.maxInfo), key: key, installedBuild: installed.build)
    let archive = read(a[2] + "/update.zip", limit: UpdateVerifier.maxArchive)
    try UpdateVerifier.check(archive: archive, info)
    var template = Array((tools + "/.levervpn.XXXXXX").utf8CString)
    guard mkdtemp(&template) != nil else { fail(.install) }
    stage = String(cString: template)
    try archive.write(to: URL(fileURLWithPath: stage! + "/update.zip"))
} catch { fail(error as? UpdateError ?? .install) }

let dir = stage!, app = dir + "/LeverVPN.app"
guard run(["/usr/bin/ditto", "-x", "-k", "--noextattr", "--norsrc", dir + "/update.zip", dir]),
      (try? FileManager.default.contentsOfDirectory(atPath: dir).sorted()) == ["LeverVPN.app", "update.zip"],
      run(["/usr/bin/codesign", "--verify", "--deep", "--strict", "-R", "=cdhash H\"\(info.cdhash)\"", app]),
      let plist = NSDictionary(contentsOfFile: app + "/Contents/Info.plist"),
      plist["CFBundleIdentifier"] as? String == "com.levervpn.app", plist["CFBundleVersion"] as? String == String(info.build)
else { fail(.badArchive) }

// 앱이 종료되기를 기다렸다가 교체해야 하므로 설치는 따로 떼어 실행한다.
var attr: posix_spawnattr_t?; posix_spawnattr_init(&attr); posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID))
var files: posix_spawn_file_actions_t?; posix_spawn_file_actions_init(&files)
for fd in 0...2 { posix_spawn_file_actions_addopen(&files, Int32(fd), "/dev/null", O_RDWR, 0) }
let args = ["/bin/zsh", "-f", app + "/Contents/Resources/Components/setup.sh", String(uid), String(pid)]
var argv = args.map { strdup($0) } + [nil], envp: [UnsafeMutablePointer<CChar>?] = [strdup("PATH=/usr/bin:/bin:/usr/sbin:/sbin"), nil], child: pid_t = 0
guard posix_spawn(&child, "/bin/zsh", &files, &attr, &argv, &envp) == 0 else { fail(.install) }
