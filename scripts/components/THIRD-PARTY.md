# 함께 배포하는 소프트웨어

LeverVPN 앱 안의 `Contents/Resources/Components`에는 아래 프로그램이 별도 실행 파일로 들어 있습니다.

## openfortivpn @OPENFORTIVPN@

- 라이선스: GNU GPL v3 이상, OpenSSL 연결 예외 포함 (`LICENSE.openfortivpn`, `LICENSE.OpenSSL-exception`)
- 소스: <https://github.com/adrienverge/openfortivpn/archive/refs/tags/v@OPENFORTIVPN@.tar.gz>. 같은 소스 파일을 LeverVPN 릴리스에도 함께 올립니다.
- 소스 코드는 고치지 않았습니다. 빌드한 뒤 라이브러리를 찾는 경로를 앱 안으로 바꾸고 다시 서명했습니다. 이 과정은 LeverVPN 소스의 `scripts/build.sh`에 있습니다.

## OpenSSL @OPENSSL@

- 라이선스: Apache License 2.0 (`LICENSE.openssl`)
- 소스: <https://github.com/openssl/openssl/releases/download/openssl-@OPENSSL@/openssl-@OPENSSL@.tar.gz>
