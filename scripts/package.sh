#!/bin/zsh -f
# 빌드한 앱으로 배포 파일을 만든다. 올리지는 않는다. 사용법: package.sh <출력 폴더> [빌드 폴더]
set -e
B=${2:-${0:A:h}/../build}; B=${B:A}; OUT=${1:?출력 폴더}; mkdir -p $OUT; OUT=${OUT:A}
v=$(plutil -extract CFBundleShortVersionString raw $B/app-payload/Contents/Info.plist)
W=$(mktemp -d); trap 'rm -rf $W' EXIT
mkdir $W/dmg; ditto --noextattr --norsrc $B/app-payload $W/dmg/LeverVPN.app
codesign --verify --deep --strict $W/dmg/LeverVPN.app
ditto -c -k --norsrc --noextattr --keepParent $W/dmg/LeverVPN.app $OUT/LeverVPN-$v.zip
ln -s /Applications "$W/dmg/응용 프로그램"
cp $B/app-payload/Contents/Resources/Components/THIRD-PARTY.md $W/dmg/
hdiutil create -quiet -ov -format UDZO -fs HFS+ -volname LeverVPN -srcfolder $W/dmg $OUT/LeverVPN-$v.dmg
print $v
