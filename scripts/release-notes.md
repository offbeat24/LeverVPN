FortiClient 없이 FortiGate SSL VPN에 연결하는 macOS 메뉴바 앱과 위젯입니다.

**바뀐 점:** @CHANGES@

이미 설치했다면 앱 메뉴의 `업데이트 확인…`을 누르세요.

**필요한 것:** Apple Silicon Mac, macOS 26 이상, 아이디와 비밀번호로 로그인하는 SSL VPN (OTP와 SSO는 지원하지 않습니다)

### 설치
1. 아래 Assets에서 `LeverVPN-@VERSION@.dmg`를 내려받아 엽니다.
2. LeverVPN을 `응용 프로그램` 폴더로 옮긴 뒤 엽니다.
3. Apple 공증을 받지 않은 앱이라 처음에는 macOS가 막습니다. 경고 창을 닫고 `시스템 설정 → 개인정보 보호 및 보안`의 아래쪽에서 `그래도 열기`를 누른 다음 Mac 암호를 입력하세요. 이 페이지에서 직접 받은 파일일 때만 허용하세요.
4. `설치`를 누르고 관리자 암호를 입력합니다.
5. VPN 주소, 포트, 아이디, 비밀번호를 넣고 `저장`을 누릅니다. 처음 보는 서버면 신뢰할지 한 번 묻습니다. 회사나 집처럼 믿을 수 있는 네트워크에서 하세요.

회사에서 관리하는 Mac은 공증되지 않은 앱을 막아 두었을 수 있습니다. 회사 VPN에 쓰기 전에 회사 정책에서 허용하는지 확인하세요.

### 다른 파일
- `LeverVPN-@VERSION@.zip`, `latest.json`: 앱이 업데이트할 때 쓰는 파일
- `openfortivpn-@ENGINE@-source.tar.gz`: 함께 넣은 VPN 엔진(GPL v3 이상, OpenSSL 예외)의 소스. OpenSSL을 포함한 라이선스와 소스 위치는 DMG 안의 `THIRD-PARTY.md`에 있습니다.
