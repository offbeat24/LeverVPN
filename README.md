# LeverVPN

FortiClient 없이 FortiGate SSL VPN에 연결하는 macOS 메뉴바 앱입니다. 바탕화면의 토글 스위치 위젯을 눌러 켜고 끌 수 있습니다.

<img src="design/widget-preview.png" alt="상태별 위젯" width="720">

- 접속 정보를 한 번 저장하면 다음부터 한 번 눌러 연결합니다. 비밀번호는 macOS Keychain에만 저장합니다.
- 연결된 동안에는 Mac이 저절로 잠들지 않게 막습니다(설정에서 끌 수 있음).
- 연결이 끊기면 알림을 보내고, 자동으로 다시 연결하지 않습니다.
- 처음 설정할 때 확인한 서버 인증서 지문과 다르면 연결하지 않습니다.

Fortinet과 관련이 없는 개인 프로젝트입니다. 회사 VPN에 쓰기 전에 회사 정책에서 허용하는지 확인하세요.

## 필요한 것

- Apple Silicon Mac
- **macOS 26 이상.** 함께 넣은 VPN 엔진이 macOS 26용입니다.
- 아이디와 비밀번호로 로그인하는 SSL VPN. 추가 인증(OTP, SSO)은 지원하지 않습니다.

## 설치

1. Releases에서 `LeverVPN-버전.dmg`를 내려받아 엽니다.
2. LeverVPN을 `응용 프로그램` 폴더로 옮긴 뒤 엽니다.
3. Apple의 공증을 받지 않은 앱이라 처음에는 macOS가 열지 못하게 막습니다. 경고 창을 닫고 `시스템 설정 → 개인정보 보호 및 보안`의 아래쪽에서 LeverVPN 옆 `그래도 열기`를 누른 다음 Mac 암호를 입력하세요. 직접 내려받은 파일이 맞는지 확인한 경우에만 허용하세요.
4. `설치`를 누르고 Mac 관리자 암호를 입력합니다. VPN 연결에 필요한 도우미와 엔진이 설치됩니다.
5. VPN 주소, 포트, 아이디, 비밀번호를 입력하고 `저장`을 누릅니다. 처음 보는 서버면 신뢰할지 한 번 묻습니다. 회사나 집처럼 믿을 수 있는 네트워크에서 하세요.
6. 바탕화면을 오른쪽 클릭하고 `위젯 편집`에서 LeverVPN을 추가합니다.

메뉴바 아이콘을 누르면 연결하고, 한 번 더 누르면 해제합니다. 오른쪽 클릭하면 메뉴가 나옵니다. 노치나 다른 아이콘 때문에 가려져 있으면 위젯 오른쪽 위의 작은 톱니를 누르거나, 응용 프로그램 폴더나 Spotlight에서 LeverVPN을 한 번 더 여세요. 연결, 설정, 업데이트, 종료가 있는 패널이 나옵니다.

한 번 신뢰한 뒤 서버의 인증서가 바뀌면 비밀번호를 보내지 않고 접속을 멈춥니다. 인증서 지문은 신뢰를 묻는 창의 `자세히 보기`에서 확인할 수 있습니다.

회사에서 관리하는 Mac은 공증되지 않은 앱을 막아 두었을 수 있습니다.

## 업데이트와 삭제

새 버전이 있으면 메뉴에 `업데이트…`가 나타납니다. 누르면 내려받아 서명을 확인하고, 관리자 암호를 한 번 물은 뒤 설치하고 앱을 다시 엽니다. 설치하는 동안 VPN은 끊깁니다. 업데이트 뒤 Keychain 접근을 다시 물을 수 있습니다.

삭제하려면 메뉴에서 `LeverVPN 삭제…`를 누르세요. 앱, 도우미, 저장한 접속 정보를 모두 지웁니다.

## 보안

- 관리자 권한은 별도 도우미만 가지며, 함께 설치된 그 빌드의 앱과 설치한 사용자의 요청만 받습니다.
- 도우미와 엔진은 root만 바꿀 수 있는 폴더에 설치합니다. 설치할 때 복사본의 서명 값을 다시 확인합니다.
- 업데이트는 Ed25519 서명이 맞고 지금보다 새 버전일 때만 설치합니다. 설치에 실패하면 이전 버전으로 되돌립니다.
- 새 버전을 확인할 때 앱 버전이나 접속 정보를 보내지 않습니다. 다만 파일을 제공하는 GitHub에는 IP 주소가 보입니다.

## 직접 빌드

Xcode Command Line Tools와 Homebrew의 `openfortivpn`(OpenSSL 4 포함)이 필요합니다.

```sh
brew install openfortivpn
scripts/build.sh          # 빌드와 테스트. VPN에 접속하거나 화면에 창을 띄우지 않습니다
sudo scripts/install.sh   # 직접 빌드한 앱 설치
```

| 폴더 | 내용 |
| --- | --- |
| `Sources/App` | 메뉴바 앱, 설정, 업데이트 |
| `Sources/Widget`, `Sources/Design` | 위젯과 스위치 그림 |
| `Sources/Helper`, `Sources/HelperKit` | root 권한 도우미. 엔진 실행과 정리 |
| `Sources/Setup`, `scripts/components` | 설치, 업데이트, 삭제 |
| `Sources/Shared` | 함께 쓰는 상태, 메시지, 업데이트 확인 |
| `Tests` | 가짜 엔진과 가짜 서버로 하는 시험 |

배포 파일은 `scripts/release.sh`로 만듭니다. 처음 한 번은 `scripts/update-key.sh`로 업데이트 서명 키를 만들어야 합니다.

## 라이선스

LeverVPN은 [GNU GPL v3](LICENSE)로 배포합니다.

앱에 함께 넣은 openfortivpn(GPL v3 이상, OpenSSL 예외)과 OpenSSL(Apache 2.0)의 라이선스와 소스 위치는 [THIRD-PARTY.md](scripts/components/THIRD-PARTY.md)에 있습니다.
