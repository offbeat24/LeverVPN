#!/bin/zsh -f
# 가짜 서버와 가짜 루트로 업데이트를 시험한다: 정상, 위조, 변조, 낮은 버전, 중단된 다운로드, 되돌리기.
cd ${0:A:h}/..
W=$(mktemp -d); W=${W:A}; bad=0; source Tests/fake-root.zsh; T=$PWD/build/test
read priv pub <<< $($T/release-tool testkey); read evil evilpub <<< $($T/release-tool testkey)
mkdir -p $W/{n,o,srv/{good,forged,tampered,cut,swapped}}
app $W/o/LeverVPN.app 1.0 10 & app $W/n/LeverVPN.app 1.1 11 & wait
cp -R $W/o/LeverVPN.app $A
sh -c "$(sed 's#/usr/sbin/chown -R root:wheel "$S"#:#' <<< "$($T/update command $A $(cdhash $A) $TOOLS)")" >/dev/null || { print "실패 업데이트 시험 준비"; exit 1 }
ditto -c -k --norsrc --noextattr --keepParent $W/n/LeverVPN.app $W/srv/good/LeverVPN-1.1.zip
sign() { LEVER_TEST_PRIVATE=$1 $T/release-tool sign $2/LeverVPN-1.1.zip 1.1 11 ${3:-$(cdhash $W/n/LeverVPN.app)} 14.0 $2/latest.json }
sign $priv $W/srv/good
cp $W/srv/good/*.zip $W/srv/forged; sign $evil $W/srv/forged
cp $W/srv/good/* $W/srv/tampered; printf X | dd of=$W/srv/tampered/LeverVPN-1.1.zip bs=1 seek=5000 conv=notrunc 2>/dev/null
cp $W/srv/good/* $W/srv/cut
cp $W/srv/good/*.zip $W/srv/swapped; sign $priv $W/srv/swapped $(cdhash $W/o/LeverVPN.app)
# cut 폴더의 zip은 절반만 보내고 연결을 끊는다.
cat > $W/server.py <<'P'
import http.server, os, sys
os.chdir(sys.argv[1])
class H(http.server.SimpleHTTPRequestHandler):
    def do_GET(s):
        open(sys.argv[3], 'a').write(s.path + ' ' + str(sorted(s.headers.items())) + '\n')
        if s.path.startswith('/cut/') and s.path.endswith('.zip'):
            d = open('.' + s.path, 'rb').read(); s.send_response(200); s.send_header('Content-Length', str(len(d))); s.end_headers()
            s.wfile.write(d[:len(d) // 2]); s.wfile.flush(); s.connection.close(); return
        super().do_GET()
    def log_message(s, *a): pass
srv = http.server.ThreadingHTTPServer(('127.0.0.1', 0), H); open(sys.argv[2], 'w').write(str(srv.server_port)); srv.serve_forever()
P
python3 $W/server.py $W/srv $W/port $W/requests & server=$!
trap 'kill $server 2>/dev/null; rm -rf $W' EXIT
until_ '[[ -s $W/port ]]'; U=http://127.0.0.1:$(<$W/port)
ok "배포 확인 도구가 정상 파일을 통과시킴" 'LEVER_TEST_PUBLIC=$pub $T/release-tool verify $W/srv/good/latest.json $W/srv/good/LeverVPN-1.1.zip >/dev/null'
ok "배포 확인 도구가 위조와 변조를 거부" '! LEVER_TEST_PUBLIC=$pub $T/release-tool verify $W/srv/forged/latest.json $W/srv/forged/LeverVPN-1.1.zip 2>/dev/null && ! LEVER_TEST_PUBLIC=$pub $T/release-tool verify $W/srv/tampered/latest.json $W/srv/tampered/LeverVPN-1.1.zip 2>/dev/null'
get() { $T/update $U/$1/latest.json ${3:-$pub} ${2:-10} $4 }
ok "위조한 서명 거부" '[[ $(get forged) == badSignature ]]'
ok "변조한 파일 거부" '[[ $(get tampered) == badArchive ]]'
ok "중단된 다운로드 거부" '[[ $(get cut) == download ]]'
ok "같은 버전과 낮은 버전 거부" '[[ $(get good 11) == notNewer && $(get good 12) == notNewer ]]'
ok "없는 업데이트 정보" '[[ $(get none) == download ]]'
ok "지원하지 않는 macOS에는 제안하지 않음" '[[ $(get good 10 $pub 13) == unsupportedOS ]]'
good=$(get good); ok "정상 업데이트 내려받기" '[[ -s $good/update.zip && -s $good/latest.json ]]'
ok "앱 버전이나 기기 정보를 보내지 않음" '[[ -s $W/requests ]] && ! grep -qiE "cookie|darwin|cfnetwork|mac ?os" $W/requests'
export LEVER_TEST_ROOT=$R LEVER_TEST_PUBLIC=$pub
# root 단계: 내려받은 뒤 바뀐 파일도 다시 걸러야 한다. 종료를 기다릴 앱 대신 잠깐 사는 프로세스를 쓴다.
root() { command sleep ${2:-0.1} & app_pid=$!; $T/setup update $1 $(id -u) $app_pid 2>&1 }
rejects() { mkdir -p $W/in; rm -f $W/in/*(N); cp $W/srv/$1/latest.json $W/in/; cp $W/srv/$1/LeverVPN-1.1.zip $W/in/update.zip; root $W/in | grep -q "levervpn:$2" && [[ $(build $A) == 10 && -z $(ls -A $TOOLS | grep "^\.levervpn") ]] }
ok "root 단계에서 위조 거부" 'rejects forged badSignature'
ok "root 단계에서 변조 거부" 'rejects tampered badArchive'
ok "root 단계에서 다른 앱 거부" 'rejects swapped badArchive'
ok "root 단계에서 심볼릭 링크 거부" 'mkdir $W/ln; cp $good/latest.json $W/ln; ln -s $good/update.zip $W/ln/update.zip; root $W/ln | grep -q levervpn:badArchive'
touch $W/unhealthy; root $good
ok "설치 실패 시 이전 버전으로 복구" 'until_ "[[ -s $D/last-update.json ]]" && [[ $(plutil -extract ok raw $D/last-update.json) == false && $(build $A) == 10 && $(plutil -extract build raw $D/client.json) == 10 ]] && until_ "[[ -z \$(ls -A $TOOLS | grep levervpn\\. | grep -v ^com) ]]"'
rm -f $W/unhealthy $D/last-update.json; root $good 1.5
ok "앱이 종료될 때까지 교체하지 않음" 'kill -0 $app_pid && [[ $(build $A) == 10 ]]'
ok "정상 업데이트 설치" 'until_ "[[ -s $D/last-update.json ]]" && [[ $(plutil -extract ok raw $D/last-update.json) == true && $(build $A) == 11 && $(plutil -extract cdhash raw $D/client.json) == $(cdhash $A) ]]'
ok "업데이트 뒤 이전 위젯을 끝냄" 'grep -q "LeverVPNWidget" $W/pkill'
ok "설치 뒤 앱 다시 열기" 'until_ "grep -q \"asuser.*sudo -H -u.*env -i HOME=\" $W/launchctl"'
ok "이전 버전으로 내리기 거부" 'root $good | grep -q levervpn:notNewer'
until_ '[[ -z $(ls -A $TOOLS | grep "^\.levervpn") ]]'; ok "임시 폴더 정리" '[[ -z $(ls -A $TOOLS | grep "^\.levervpn") ]]'
rm -rf $good; exit $bad
