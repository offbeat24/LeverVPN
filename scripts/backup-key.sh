#!/bin/zsh -f
# 업데이트 서명 키를 암호로 잠가 백업하거나 되살린다. 백업 파일과 암호는 서로 다른 곳에 보관한다.
# 사용법: backup-key.sh <백업 파일.levervpn-key>          백업
#         backup-key.sh --restore <백업 파일.levervpn-key>  되살리기
set -e -o pipefail
umask 077
[[ $1 == --restore ]] && { restore=1; shift }
FILE=${1:?백업 파일 경로}; FILE=${FILE:A}
cd ${0:A:h}/..
[[ -d /Library/Developer/CommandLineTools ]] && export DEVELOPER_DIR=/Library/Developer/CommandLineTools
W=$(mktemp -d); trap 'rm -rf $W' EXIT
swiftc -swift-version 5 -o $W/release-tool Sources/Shared/Update.swift scripts/release-tool/main.swift
enc=(/usr/bin/openssl enc -aes-256-cbc -pbkdf2 -iter 600000)
if [[ -n $restore ]]; then
  $enc -d -in $FILE | $W/release-tool import
else
  [[ ! -e $FILE ]] || { print "[중단] 같은 이름의 파일이 있습니다."; exit 1 }
  print "백업 파일을 잠글 새 암호를 두 번 입력하세요. Keychain 접근을 물으면 허용하세요."
  $W/release-tool export | $enc -salt -out $FILE || { rm -f $FILE; print "[중단] 백업하지 못했습니다."; exit 1 }
  print "백업했습니다: $FILE"
fi
