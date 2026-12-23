#!/bin/zsh -f
# LeverVPN 설치. 첫 설치와 업데이트가 함께 쓴다. root만 쓸 수 있는 폴더로 복사하고 서명을 확인한 앱 안에서 실행된다.
# 사용법: setup.sh <uid> [종료를 기다릴 앱 pid]
set -e
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 022
TOOLS=/Library/PrivilegedHelperTools; DIR=$TOOLS/com.levervpn; APP=/Applications/LeverVPN.app
JOB=/Library/LaunchDaemons/com.levervpn.helper.plist; LABEL=com.levervpn.helper
C=${0:A:h}; SRC=${C:h:h:h}; STAGE=${SRC:h}; uid=${1:-0}; pid=${2:-}
why="설치하지 못했습니다."; phase=check
stop() { why=$1; print -ru2 -- "$1"; exit 1 }
cdhash() { codesign -dvvv $1 2>&1 | sed -n 's/^CDHash=//p' }
healthy() { sleep 1; launchctl print system/$LABEL 2>/dev/null | grep -q 'state = running' }
result() { [[ -d $DIR ]] && print -r -- "{\"ok\":$1,\"version\":\"$version\",\"message\":\"$2\"}" > $DIR/last-update.json || true }
finish() {
  local rc=$?; trap - EXIT; set +e
  if [[ $rc != 0 && $phase == replace ]]; then
    # 새 파일을 치우고 이전 버전으로 되돌린다.
    launchctl bootout system/$LABEL 2>/dev/null; sleep 1
    rm -rf $DIR; rm -f $JOB
    [[ -e $STAGE/old/tools ]] && mv $STAGE/old/tools $DIR
    if [[ -e $STAGE/old/app ]]; then rm -rf $APP; mv $STAGE/old/app $APP; fi
    if [[ -e $STAGE/old/job.plist ]]; then cp $STAGE/old/job.plist $JOB; chmod 644 $JOB; launchctl bootstrap system $JOB; fi
  fi
  if [[ -n $pid ]]; then
    [[ $rc == 0 ]] && result true "" || result false $why
    # root의 HOME이 넘어가면 앱이 사용자의 Keychain을 찾지 못하므로 새 환경으로 연다.
    launchctl asuser $uid sudo -H -u "#$uid" /bin/sh -c 'exec /usr/bin/env -i HOME="$HOME" USER="$USER" LOGNAME="$LOGNAME" PATH=/usr/bin:/bin:/usr/sbin:/sbin /usr/bin/open "$1"' sh $APP
  fi
  [[ $STAGE == $TOOLS/.levervpn.* ]] && rm -rf $STAGE
  exit $rc
}
[[ $EUID == 0 ]] || stop "관리자 권한이 필요합니다."
[[ $STAGE == $TOOLS/.levervpn.* ]] || stop "설치 위치가 올바르지 않습니다."
trap finish EXIT
[[ $uid == <500-> ]] || stop "일반 사용자 계정에서 설치하세요."
version=$(plutil -extract CFBundleShortVersionString raw $SRC/Contents/Info.plist); build=$(plutil -extract CFBundleVersion raw $SRC/Contents/Info.plist)
[[ $build == <1-> ]] || stop "버전을 읽지 못했습니다."
[[ -z $(find $SRC -type l) ]] || stop "앱에 심볼릭 링크가 있습니다."
xattr -cr $SRC; chown -R root:wheel $STAGE; chmod -R u=rwX,go=rX $SRC
for f in $SRC $SRC/Contents/PlugIns/LeverVPNWidget.appex $C/{levervpn-helper,levervpn-setup,openfortivpn,libssl.4.dylib,libcrypto.4.dylib}; do codesign --verify --strict $f || stop "서명이 깨졌습니다."; done
hash=$(cdhash $SRC); [[ $hash =~ '^[0-9a-f]{40}$' ]] || stop "앱 서명을 읽지 못했습니다."
if [[ -e $APP ]]; then
  [[ $(plutil -extract CFBundleIdentifier raw $APP/Contents/Info.plist 2>/dev/null) == com.levervpn.app ]] || stop "응용 프로그램 폴더에 이름이 같은 다른 앱이 있습니다."
fi
if [[ -n $pid ]]; then
  for i in {1..60}; do kill -0 $pid 2>/dev/null || break; sleep 1; done
  kill -0 $pid 2>/dev/null && stop "LeverVPN이 종료되지 않아 업데이트하지 못했습니다."
fi
swap=0; [[ -e $APP && $(cdhash $APP) == $hash ]] || swap=1
[[ $swap == 1 ]] && pgrep -x LeverVPN >/dev/null && stop "LeverVPN을 종료한 뒤 다시 실행하세요."

mkdir $STAGE/old; cp -R $C $STAGE/tools
# 이 빌드의 앱과 이 사용자만 도우미를 쓸 수 있다.
print -n "{\"cdhash\":\"$hash\",\"uid\":$uid,\"build\":$build}" > $STAGE/tools/client.json; chmod 644 $STAGE/tools/client.json
phase=replace
launchctl bootout system/$LABEL 2>/dev/null && sleep 1 || true
[[ ! -e $JOB ]] || cp $JOB $STAGE/old/job.plist
[[ ! -e $DIR ]] || mv $DIR $STAGE/old/tools
mv $STAGE/tools $DIR
if [[ $swap == 1 ]]; then [[ ! -e $APP ]] || mv $APP $STAGE/old/app; cp -R $SRC $APP; fi
cp $C/com.levervpn.helper.plist $JOB; chown root:wheel $JOB; chmod 644 $JOB
launchctl bootstrap system $JOB || stop "도우미를 등록하지 못했습니다."
healthy || stop "도우미가 실행되지 않았습니다."
phase=done
# 이전 버전의 위젯 프로세스가 남아 있으면 macOS가 새 위젯 화면을 거부한다.
# 사용자가 앱을 직접 바꿔 넣은 경우에도 남으므로, 항상 새 앱을 다시 등록하고 위젯 프로세스를 끝낸다.
[[ $swap == 0 ]] || touch $APP
sudo -H -u "#$uid" /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f $APP || true
pkill -x -U $uid LeverVPNWidget || true
print "설치했습니다."
