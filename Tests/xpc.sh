#!/bin/zsh -f
# 시험용 도우미를 로그인 사용자의 launchd에 잠시 올려 XPC, 호출자 확인, 강제 종료를 시험한다.
# 관리자 권한과 실제 VPN을 쓰지 않는다. 끝나면 지운다.
cd ${0:A:h}/..
B=$PWD/build/test; T=$(mktemp -d); T=${T:A}; S=com.levervpn.test.$$; U=gui/$(id -u); bad=0
trap 'launchctl bootout $U/$S 2>/dev/null; pkill -f "^$T/d/openfortivpn"; rm -rf $T' EXIT
ok() { if eval "$2"; then print "통과 $1"; else print "실패 $1"; [[ -n $3 ]] && cat $3; bad=1; fi }
mkdir -m 755 $T/d; cp $B/openfortivpn $B/helper $T/d/
for f in libssl.4.dylib libcrypto.4.dylib openssl.cnf cert.pem; do : > $T/d/$f; done
cp $B/xpc-client $T/good; cp $B/xpc-client $T/evil
codesign -f -s - -o runtime -i com.levervpn.good $T/good 2>/dev/null; codesign -f -s - -o runtime -i com.levervpn.evil $T/evil 2>/dev/null
h=$(codesign -dvvv $T/good 2>&1 | sed -n 's/^CDHash=//p')
print -n "{\"cdhash\":\"$h\",\"uid\":$(id -u)}" > $T/d/client.json; chmod 644 $T/d/*(.); chmod 755 $T/d/openfortivpn $T/d/helper
cat > $T/job.plist <<P
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>Label</key><string>$S</string>
<key>ProgramArguments</key><array><string>$T/d/helper</string></array><key>MachServices</key><dict><key>$S</key><true/></dict>
<key>RunAtLoad</key><true/><key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict><key>ThrottleInterval</key><integer>1</integer>
<key>EnvironmentVariables</key><dict><key>LEVER_TEST_DIR</key><string>$T/d</string><key>LEVER_TEST_SERVICE</key><string>$S</string><key>LEVER_TEST_RUN</key><string>$T/run</string></dict>
</dict></plist>
P
launchctl bootstrap $U $T/job.plist || exit 1
engine() { pgrep -f "^$T/d/openfortivpn" }
helper() { pgrep -f "^$T/d/helper" }
until_() { for i in {1..60}; do eval "$1" && return 0; sleep 0.1; done; return 1 }

$T/good $S ok 0.2 > $T/1; cat $T/1 | tr '\n' ';'; print
ok "등록된 앱의 연결과 해제" 'grep -q "status connected" $T/1 && grep -q "status disconnected -" $T/1'
ok "해제 뒤 엔진 종료" 'until_ "! engine >/dev/null"'
$T/evil $S ok 0.2 > $T/2 & e=$!; until_ "! kill -0 $e 2>/dev/null"; kill $e 2>/dev/null
ok "다른 서명의 앱 거부" 'grep -q "refresh denied" $T/2 && ! grep -q "reply ok" $T/2 && ! engine >/dev/null'
$T/good $S badcert 0.2 > $T/3; ok "인증서 불일치 전달" 'grep -q "disconnected certificateMismatch" $T/3'

$T/good $S ok 20 > $T/4 & c=$!; until_ 'grep -q "status connected" $T/4'
$T/good $S - 5 > $T/5; ok "다른 연결이 닫혀도 터널 유지" 'grep -q "refresh connected" $T/5 && sleep 0.3 && engine >/dev/null'
kill -9 $c; ok "앱 강제 종료 뒤 엔진 정리" 'until_ "! engine >/dev/null"'

: > $T/run/deleted-routes
$T/good $S ok 20 > $T/6 & c=$!; until_ 'grep -q "status connected" $T/6'
p=$(helper); kill -9 $p
ok "도우미 강제 종료를 앱이 알아챔" 'until_ "grep -q lost $T/6"'
ok "도우미 강제 종료 뒤 엔진 정리" 'until_ "! engine >/dev/null"'
ok "도우미가 다시 뜸" 'until_ "helper >/dev/null" && [[ $(helper) != $p ]]'
ok "남은 서버 경로 정리" 'until_ "grep -q 192.0.2.1 $T/run/deleted-routes" && [[ ! -e $T/run/session.json ]]'
kill -9 $c 2>/dev/null
$T/good $S ok 0.2 > $T/7; ok "다시 뜬 도우미로 연결" 'grep -q "status connected" $T/7'
kill $(helper); ok "도우미 정상 종료" 'until_ "! helper >/dev/null"'

# 앱 자체를 가짜 엔진에 연결한다.
cp $B/LeverVPN $T/app; codesign -f -s - -o runtime -i com.levervpn.selftest $T/app 2>/dev/null
h=$(codesign -dvvv $T/app 2>&1 | sed -n 's/^CDHash=//p')
print -n "{\"cdhash\":\"$h\",\"uid\":$(id -u)}" > $T/d/client.json
app() { LEVER_TEST_KEYCHAIN=$S LEVER_TEST_SERVICE=$S LEVER_TEST_USER=$1 LEVER_TEST_IMAGE=$B/settings.png $T/app > $T/a-$1 2>&1 }
app ok; ok "앱 Keychain 저장과 삭제" 'grep -q "keychain true" $T/a-ok && grep -q "deleted true" $T/a-ok'
ok "앱 상태 표시" 'grep -q "연결 중… > 연결됨 > 연결 해제 중… > 연결 안 됨$" $T/a-ok && grep -q "problem -" $T/a-ok' $T/a-ok
app drop; ok "앱 끊김 알림, 자동 재연결 없음" '[[ $(grep -c "notify VPN 연결이 끊겼습니다" $T/a-drop) == 1 && $(grep -o "연결 중" $T/a-drop | wc -l) -eq 1 ]]' $T/a-drop
app badauth; ok "앱 로그인 실패 안내" 'grep -q "notify VPN에 연결하지 못했습니다 서버가 로그인을 거부" $T/a-badauth' $T/a-badauth
exit $bad
