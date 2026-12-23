#!/bin/zsh -f
# LeverVPN 삭제. 앱 메뉴의 "LeverVPN 삭제…"가 실행한다. 저장한 접속 정보는 앱이 먼저 지운다.
# 사용법: uninstall.sh <uid> [종료를 기다릴 앱 pid]
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
uid=${1:-0}; pid=${2:-}
[[ $EUID == 0 && $uid == <500-> ]] || { print -u2 "관리자 권한이 필요합니다."; exit 1 }
if [[ -n $pid ]]; then for i in {1..60}; do kill -0 $pid 2>/dev/null || break; sleep 1; done; fi
pgrep -x LeverVPN >/dev/null && { print -u2 "LeverVPN을 종료한 뒤 다시 실행하세요."; exit 1 }
launchctl bootout system/com.levervpn.helper 2>/dev/null && sleep 1
rm -rf /Library/PrivilegedHelperTools/com.levervpn /Applications/LeverVPN.app /var/run/com.levervpn
rm -f /Library/LaunchDaemons/com.levervpn.helper.plist
sudo -H -u "#$uid" /bin/sh -c 'rm -f ~/"Library/Application Support/LeverVPN/widget.json"; rmdir ~/"Library/Application Support/LeverVPN" 2>/dev/null'
print "삭제했습니다."
