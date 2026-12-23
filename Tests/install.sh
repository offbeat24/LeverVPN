#!/bin/zsh -f
# 첫 설치와 삭제를 가짜 루트에서 시험한다.
cd ${0:A:h}/..
W=$(mktemp -d); W=${W:A}; trap 'rm -rf $W' EXIT; bad=0; source Tests/fake-root.zsh
mkdir $W/new; app $W/new/LeverVPN.app 1.0 10
# 앱이 관리자 권한으로 실행할 명령을 그대로 쓰되 chown만 뺀다.
setup() { sh -c "$(build/test/update command $1 $2 $TOOLS | sed 's#/usr/sbin/chown -R root:wheel "$S"#:#')" > $W/out 2>&1 }
cp -R $W/new/LeverVPN.app $A; h=$(cdhash $A)
setup $A $h; rc=$?
ok "DMG에서 옮긴 앱으로 첫 설치" '[[ $rc == 0 ]] || { cat $W/out; false; }'
ok "직접 바꿔 넣은 앱을 설치해도 이전 위젯을 끝냄" 'grep -q "LeverVPNWidget" $W/pkill'
P=build/app-payload/Contents
ok "앱과 위젯의 버전이 같음" '[[ $(build build/app-payload) == $(build $P/PlugIns/LeverVPNWidget.appex) && $(plutil -extract CFBundleShortVersionString raw $P/Info.plist) == $(plutil -extract CFBundleShortVersionString raw $P/PlugIns/LeverVPNWidget.appex/Contents/Info.plist) ]]'
ok "파일 배치" '[[ -x $D/levervpn-helper && -x $D/levervpn-setup && -x $D/openfortivpn && -f $D/openssl.cnf && -f $D/uninstall.sh && -f $R/Library/LaunchDaemons/com.levervpn.helper.plist ]]'
ok "이 빌드와 사용자만 허용" '[[ $(plutil -extract cdhash raw $D/client.json) == $h && $(plutil -extract uid raw $D/client.json) == $(id -u) && $(plutil -extract build raw $D/client.json) == 10 ]]'
ok "라이선스 고지 포함" '[[ -s $D/LICENSE.openfortivpn && -s $D/LICENSE.OpenSSL-exception && -s $D/LICENSE.openssl ]] && ! grep -q "@" $D/THIRD-PARTY.md'
ok "위젯 포함과 샌드박스" 'codesign -d --entitlements - $A/Contents/PlugIns/LeverVPNWidget.appex 2>/dev/null | grep -q app-sandbox'
ok "배포 빌드에 시험용 주소 없음" '! strings -a build/app-payload/Contents/MacOS/LeverVPN build/helper/levervpn-setup | grep -qE "localhost|127\.0\.0\.1|LEVER_TEST" && ! plutil -extract NSAppTransportSecurity raw build/app-payload/Contents/Info.plist >/dev/null 2>&1'
ok "앱 아이콘 포함" '[[ -s $A/Contents/Resources/AppIcon.icns ]]'
ok "다른 사용자가 쓸 수 없음" '[[ -z $(find $D -perm +022) ]]'
ok "임시 폴더 정리" '[[ -z $(ls -A $TOOLS | grep "^\.levervpn") ]]'
setup $A $h; ok "다시 설치" '[[ $? == 0 && -x $D/levervpn-helper ]]'
cp -R $A $W/bad.app; print x >> $W/bad.app/Contents/Resources/Components/setup.sh; rm -rf $D
setup $W/bad.app $h; ok "바뀐 앱은 설치 거부" '[[ $? != 0 && ! -e $D ]]'
setup $A ${h//[0-9]/a}; ok "서명 값이 다르면 설치 거부" '[[ $? != 0 && ! -e $D ]]'
rm -f $R/Library/LaunchDaemons/*(N); touch $W/unhealthy; setup $A $h; ok "첫 설치 실패 시 흔적 없음" '[[ $? != 0 && ! -e $D && ! -e $R/Library/LaunchDaemons/com.levervpn.helper.plist && -d $A && -z $(ls -A $TOOLS) ]]'
rm $W/unhealthy; setup $A $h
zsh -f $D/uninstall.sh $(id -u) >/dev/null; ok "삭제" '[[ $? == 0 && -z $(find $R -type f) ]]'
exit $bad
