#!/bin/zsh -f
# 배포 파일을 만든다: 빌드와 테스트, DMG, 업데이트용 zip, 서명된 latest.json, openfortivpn 소스. GitHub에 올리지는 않는다.
set -e
cd ${0:A:h}/..
[[ -d /Library/Developer/CommandLineTools ]] && export DEVELOPER_DIR=/Library/Developer/CommandLineTools
stop() { print "[중단] $1"; exit 1 }
grep -q 'publicKey = Data(base64Encoded: "")' Sources/Shared/Update.swift && stop "먼저 scripts/update-key.sh로 서명 키를 만드세요."
[[ -z $(git status --porcelain) ]] || stop "커밋하지 않은 변경이 있습니다."
scripts/check-public.sh
scripts/build.sh
D=$PWD/dist; rm -rf $D; v=$(scripts/package.sh $D); P=build/app-payload; C=$P/Contents/Resources/Components
swiftc -swift-version 5 -o build/release-tool Sources/Shared/Update.swift scripts/release-tool/main.swift
grep -qF "$(build/release-tool public)" Sources/Shared/Update.swift || stop "Keychain의 서명 키와 앱에 넣은 공개키가 다릅니다."
build/release-tool sign $D/LeverVPN-$v.zip $v $(plutil -extract CFBundleVersion raw $P/Contents/Info.plist) $(codesign -dvvv $P 2>&1 | sed -n 's/^CDHash=//p') $(plutil -extract LSMinimumSystemVersion raw $P/Contents/Info.plist) $D/latest.json
# GPL: 배포한 openfortivpn과 같은 버전의 소스를 함께 올린다.
e=$(sed -n 's/^openfortivpn //p' $C/VERSIONS)
curl -fsSL -o $D/openfortivpn-$e-source.tar.gz https://github.com/adrienverge/openfortivpn/archive/refs/tags/v$e.tar.gz
print "배포 파일을 만들었습니다: $D"; ls -lh $D
print "올리는 명령: gh release create v$v $D/* --title 'LeverVPN $v' --generate-notes"
