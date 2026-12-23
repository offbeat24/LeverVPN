#!/bin/zsh -f
# 업데이트 서명 키를 한 번만 만든다. 개인키는 이 Mac의 로그인 Keychain에 저장하고, 공개키만 소스에 적는다.
# 개인키를 잃으면 이미 설치된 앱에 업데이트를 보낼 수 없다.
set -e
cd ${0:A:h}/..
[[ -d /Library/Developer/CommandLineTools ]] && export DEVELOPER_DIR=/Library/Developer/CommandLineTools
W=$(mktemp -d); trap 'rm -rf $W' EXIT
swiftc -swift-version 5 -o $W/release-tool Sources/Shared/Update.swift scripts/release-tool/main.swift
key=$($W/release-tool keygen)
sed -i '' "s#publicKey = Data(base64Encoded: \"[^\"]*\")#publicKey = Data(base64Encoded: \"$key\")#" Sources/Shared/Update.swift
grep -qF "$key" Sources/Shared/Update.swift || { print "[중단] 공개키를 소스에 적지 못했습니다."; exit 1 }
print "서명 키를 만들었습니다. 공개키를 Sources/Shared/Update.swift에 적었습니다."
