#!/bin/zsh -f
# 직접 빌드한 앱을 설치한다. scripts/build.sh로 빌드한 뒤 sudo로 실행한다. 내려받은 DMG에는 필요 없다.
set -e
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
SRC=${0:A:h}/../build/app-payload; TOOLS=/Library/PrivilegedHelperTools
stop() { print -r -- "[중단] $1"; exit 1 }
[[ $EUID == 0 && ${SUDO_UID:-0} -ge 500 ]] || stop "사용할 계정으로 로그인한 터미널에서 sudo로 실행하세요."
[[ -d $SRC ]] || stop "먼저 scripts/build.sh를 실행하세요."
mkdir -p -m 755 $TOOLS; S=$(mktemp -d $TOOLS/.levervpn.XXXXXX); trap 'rm -rf $S' EXIT
cp -R $SRC $S/LeverVPN.app
zsh -f $S/LeverVPN.app/Contents/Resources/Components/setup.sh $SUDO_UID || stop "위 문제를 해결한 뒤 다시 실행하세요."
print "응용 프로그램에서 LeverVPN을 여세요."
