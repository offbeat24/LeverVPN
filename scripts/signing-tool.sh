#!/bin/zsh -f
# 서명 도구를 항상 같은 자리의 같은 파일로 두고 그 경로를 출력한다.
# Keychain의 "항상 허용"은 이 파일에만 적용되므로, 도구의 소스가 바뀔 때만 다시 만든다. 키는 Keychain 밖으로 나오지 않는다.
set -e
cd ${0:A:h}/..
[[ -d /Library/Developer/CommandLineTools ]] && export DEVELOPER_DIR=/Library/Developer/CommandLineTools
umask 077
D=${LEVER_SIGNING_DIR:-"$HOME/Library/Application Support/LeverVPN Signing"}; src=(Sources/Shared/Update.swift scripts/release-tool/main.swift)
want=$(cat $src | shasum -a 256 | cut -d' ' -f1)
if [[ ! -x $D/release-tool || $(cat $D/source.sha256 2>/dev/null) != $want ]]; then
  mkdir -p $D
  swiftc -swift-version 5 -o $D/release-tool.new $src >&2
  # 다른 코드를 끼워 넣어 키를 읽지 못하게 한다.
  codesign -f -s - -o runtime -i com.levervpn.release-tool $D/release-tool.new 2>/dev/null
  mv -f $D/release-tool.new $D/release-tool; print $want > $D/source.sha256
  print -u2 "서명 도구를 새로 만들었습니다. Keychain 접근을 물으면 Mac 로그인 암호를 넣고 '항상 허용'을 누르세요."
fi
print -r -- $D/release-tool
