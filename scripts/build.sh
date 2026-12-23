#!/bin/zsh -f
# 빌드와 자동 테스트. 관리자 권한을 쓰지 않고 실제 VPN에 접속하지 않는다.
set -e -o pipefail
# Xcode가 있어도 약관 동의나 설정 전환 없이 같은 도구로 빌드한다.
[[ -d /Library/Developer/CommandLineTools ]] && export DEVELOPER_DIR=/Library/Developer/CommandLineTools
cd ${0:A:h}/..
# LOCAL_UPDATE_TEST=<폴더>는 이 Mac의 localhost에서 업데이트를 받는 시험용 이전 버전을 그 폴더에 만든다.
R=$PWD; B=${LOCAL_UPDATE_TEST:-$R/build}; T=$B/test; F=(-swift-version 5 -target arm64-apple-macos14.0 -O)
[[ -z $LOCAL_UPDATE_TEST ]] || F+=(-D LOCAL_UPDATE_TEST)
shared=(Sources/Shared/*.swift); kit=(Sources/HelperKit/*.swift); app=(Sources/App/*.swift Sources/Design/*.swift)
rm -rf $B; mkdir -p $B; touch $B/.metadata_never_index
# 확장자를 .app으로 두면 Launchpad와 Spotlight에 설치본과 함께 두 개로 보인다. 설치할 때 이름을 바꾼다.
X=$B/app-payload/Contents/PlugIns/LeverVPNWidget.appex
mkdir -p $T/x $B/helper $B/app-payload/Contents/MacOS $X/Contents/MacOS
cp Tests/xpc-client.swift $T/x/main.swift
pids=()
swiftc $F -o $B/app-payload/Contents/MacOS/LeverVPN $shared $app & pids+=$!
swiftc $F -o $B/helper/levervpn-helper $shared $kit Sources/Helper/main.swift & pids+=$!
widget=(Sources/Shared/{Model,WidgetState}.swift Sources/Design/SwitchArt.swift)
swiftc $F -o $B/helper/levervpn-setup Sources/Shared/Update.swift Sources/Setup/main.swift & pids+=$!
swiftc $F -D TESTING -o $T/setup Sources/Shared/Update.swift Sources/Setup/main.swift & pids+=$!
swiftc $F -D TESTING -o $T/release-tool Sources/Shared/Update.swift scripts/release-tool/main.swift & pids+=$!
swiftc $F -o $T/settings $shared Sources/App/{AppModel,Bubble,CertificateProbe,HelperClient,Installer,KeychainStore,Reconnect,SettingsForm,UpdateController}.swift Tests/settings/main.swift & pids+=$!
swiftc $F -D TESTING -o $T/reconnect $shared Sources/App/{AppModel,HelperClient,KeychainStore,Reconnect}.swift Tests/reconnect/main.swift & pids+=$!
swiftc $F -o $T/update $shared Sources/App/Installer.swift Tests/update/main.swift & pids+=$!
swiftc $F -o $T/icon Sources/Design/SwitchArt.swift scripts/icon/main.swift & pids+=$!
swiftc $F -parse-as-library -application-extension -Xlinker -e -Xlinker _NSExtensionMain -o $X/Contents/MacOS/LeverVPNWidget $widget Sources/Widget/*.swift & pids+=$!
swiftc $F -o $T/widget $widget Sources/Widget/Widget.swift Tests/widget/main.swift & pids+=$!
swiftc $F -D TESTING -o $T/LeverVPN $shared $app & pids+=$!
swiftc $F -D TESTING -o $T/helper $shared $kit Sources/Helper/main.swift & pids+=$!
swiftc $F -o $T/unit $shared $kit Tests/main.swift & pids+=$!
swiftc $F -o $T/xpc-client $shared Sources/App/HelperClient.swift $T/x/main.swift & pids+=$!
swiftc $F -o $T/probe $shared Sources/App/CertificateProbe.swift Tests/probe/main.swift & pids+=$!
clang -Wall -Wextra -O1 -o $T/openfortivpn Tests/fake-engine.c & pids+=$!
for p in $pids; do wait $p; done

# 엔진과 OpenSSL을 한 폴더에 모아 Homebrew 경로에 기대지 않게 한다.
E=$(brew --prefix openfortivpn); S=$(brew --prefix openssl@4); H=$B/helper
cp $E/bin/openfortivpn $S/lib/libssl.4.dylib $S/lib/libcrypto.4.dylib $H/
cp $E/LICENSE $H/LICENSE.openfortivpn; cp $E/LICENSE.OpenSSL $H/LICENSE.OpenSSL-exception; cp $S/LICENSE.txt $H/LICENSE.openssl; chmod u+w $H/*
ev=${${E:A}:t}; sv=${${S:A}:t}; print -l "openfortivpn ${ev%_*}" "openssl ${sv%_*}" > $H/VERSIONS
sed "s/@OPENFORTIVPN@/${ev%_*}/g; s/@OPENSSL@/${sv%_*}/g" scripts/components/THIRD-PARTY.md > $H/THIRD-PARTY.md
cp scripts/components/{setup.sh,uninstall.sh,com.levervpn.helper.plist} $H/
for f in openfortivpn libssl.4.dylib libcrypto.4.dylib; do
  for l in $(otool -L $H/$f | awk '/\/(ssl|crypto|homebrew).*lib(ssl|crypto)\.4\.dylib/{print $1}'); do
    install_name_tool -change $l @loader_path/${l:t} $H/$f 2>/dev/null
  done
  [[ $f == *.dylib ]] && install_name_tool -id @loader_path/$f $H/$f 2>/dev/null
  codesign -f -s - $H/$f 2>/dev/null
  if otool -L $H/$f | tail -n +2 | grep -q homebrew; then print "엔진에 Homebrew 경로가 남아 있습니다: $f"; exit 1; fi
done
: > $H/openssl.cnf; : > $H/cert.pem
plutil -lint -s scripts/Widget-Info.plist scripts/Widget.entitlements $H/com.levervpn.helper.plist scripts/Info.plist
cp scripts/Info.plist $B/app-payload/Contents/; cp scripts/Widget-Info.plist $X/Contents/Info.plist
mkdir -p $T/AppIcon.iconset $B/app-payload/Contents/Resources; $T/icon $T/AppIcon.iconset
iconutil -c icns -o $B/app-payload/Contents/Resources/AppIcon.icns $T/AppIcon.iconset
codesign -f -s - -o runtime -i com.levervpn.helper $H/levervpn-helper 2>/dev/null
codesign -f -s - -o runtime -i com.levervpn.setup $H/levervpn-setup 2>/dev/null
# 엔진이 필요로 하는 macOS보다 낮은 버전에서는 앱이 열리지 않게 한다.
min=$(for f in openfortivpn libssl.4.dylib libcrypto.4.dylib; do vtool -show-build $H/$f | awk '/minos/{print $2}'; done | sort -V | tail -1)
[[ $min == <14->.* ]] || min=14.0
plutil -replace LSMinimumSystemVersion -string $min $B/app-payload/Contents/Info.plist
cp -R $H $B/app-payload/Contents/Resources/Components
if [[ -n $LOCAL_UPDATE_TEST ]]; then
  I=$B/app-payload/Contents/Info.plist
  for f in $I $X/Contents/Info.plist; do plutil -replace CFBundleShortVersionString -string 0.6.2 $f; plutil -replace CFBundleVersion -string 8 $f; done
  plutil -insert NSAppTransportSecurity -json '{"NSAllowsLocalNetworking":true}' $I
fi
codesign -f -s - -o runtime --entitlements scripts/Widget.entitlements $X 2>/dev/null
codesign -f -s - -o runtime $B/app-payload 2>/dev/null

[[ -n $LOCAL_UPDATE_TEST ]] || Tests/run.sh
print "빌드 완료: $B"
