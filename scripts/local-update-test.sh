#!/bin/zsh -f
# 이 Mac 안에서만 하는 업데이트 시험. 새 버전을 실제 서명 키로 서명해 localhost에서 내려 준다. Control-C로 끝낸다.
# 먼저 scripts/build.sh로 새 버전을 빌드해야 한다. 시험용 이전 버전은 --make-old로 만든다.
set -e
cd ${0:A:h}/..
[[ -d /Library/Developer/CommandLineTools ]] && export DEVELOPER_DIR=/Library/Developer/CommandLineTools
D=$PWD/dist-local; S=$D/server
if [[ $1 == --make-old ]]; then
  LOCAL_UPDATE_TEST=$PWD/build-local scripts/build.sh
  v=$(scripts/package.sh $D/old build-local)
  mv -f $D/old/LeverVPN-$v.dmg $D/LeverVPN-시험용-$v.dmg
  print "시험용 이전 버전: $D/LeverVPN-시험용-$v.dmg"
  exit
fi
P=build/app-payload
[[ -d $P ]] || { print "[중단] 먼저 scripts/build.sh를 실행하세요."; exit 1 }
v=$(scripts/package.sh $S)
swiftc -swift-version 5 -o $D/release-tool Sources/Shared/Update.swift scripts/release-tool/main.swift
print "새 버전 $v에 서명합니다. Keychain 접근을 물으면 Mac 로그인 암호를 넣고 허용하세요."
$D/release-tool sign $S/LeverVPN-$v.zip $v $(plutil -extract CFBundleVersion raw $P/Contents/Info.plist) $(codesign -dvvv $P 2>&1 | sed -n 's/^CDHash=//p') $(plutil -extract LSMinimumSystemVersion raw $P/Contents/Info.plist) $S/latest.json
print "준비됐습니다. LeverVPN 메뉴에서 '업데이트 확인…'을 누르세요. 끝나면 이 창에서 Control-C를 누르세요."
exec python3 -m http.server 8123 --bind 127.0.0.1 --directory $S
