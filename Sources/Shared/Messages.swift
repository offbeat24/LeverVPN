import Foundation

extension Failure {
    var message: String {
        switch self {
        case .invalidInput: "저장된 접속 정보가 올바르지 않습니다. 설정을 확인하세요."
        case .certificateMismatch: "서버 인증서가 등록한 것과 달라 접속하지 않았습니다. 비밀번호는 보내지 않았습니다. 회사가 인증서를 바꿨는지 확인한 뒤 설정에서 다시 저장하세요."
        case .authentication: "서버가 로그인을 거부했습니다. 아이디와 비밀번호를 확인하세요."
        case .tunnelDenied: "서버가 터널 연결을 허용하지 않았습니다."
        case .allocation: "서버가 VPN 연결을 내주지 않았습니다. 다른 기기의 연결이나 권한을 확인하세요."
        case .dnsLookup: "VPN 주소를 찾지 못했습니다. 인터넷 연결과 주소를 확인하세요."
        case .unreachable: "VPN 서버에 연결하지 못했습니다. 인터넷 연결을 확인하세요."
        case .tls: "VPN 서버와 보안 연결을 만들지 못했습니다."
        case .ppp: "VPN 네트워크 장치를 만들지 못했습니다."
        case .timeout: "시간 안에 연결되지 않아 중단했습니다."
        case .lostConnection: "VPN 연결이 끊겼습니다. 네트워크나 서버 문제일 수 있습니다."
        case .engineStopped: "VPN 프로그램이 예기치 않게 끝났습니다."
        case .otherVPN: "다른 VPN 연결이 켜져 있습니다. 먼저 끊어 주세요."
        case .helperUnavailable: "LeverVPN 도우미와 통신할 수 없습니다. 설치를 확인하세요."
        case .installation: "LeverVPN 도우미 설치가 올바르지 않습니다. 다시 설치하세요."
        case .keychain: "저장된 접속 정보를 읽지 못했습니다. LeverVPN을 종료했다가 다시 열고 Keychain 접근을 허용하세요. 계속되면 설정에서 다시 입력해 저장하세요."
        case .keychainWrite: "Keychain에 저장하지 못했습니다. LeverVPN을 종료했다가 다시 연 뒤 저장하세요."
        }
    }
}

enum DropReason {
    /// 잠자기에서 깬 직후 끊겼으면 그 사실을 알린다. 서버 세션 만료는 엔진이 구분해 주지 않는다.
    static func message(for failure: Failure, lastWake: Date?, now: Date) -> String {
        if failure == .lostConnection, let lastWake, (0...180).contains(now.timeIntervalSince(lastWake)) {
            return "Mac이 잠자기에 들어가 VPN 연결이 끊겼습니다."
        }
        return failure.message
    }
}
