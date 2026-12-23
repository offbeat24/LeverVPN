#!/bin/zsh -f
# 묶은 실제 엔진이 설정을 받아들이는지(관리자 권한이 없어 접속 전에 끝난다)와 인증서 확인을 로컬에서 시험한다.
cd ${0:A:h}/..
H=$PWD/build/helper; T=$PWD/build/test; W=$(mktemp -d); bad=0
trap 'kill $s 2>/dev/null; rm -rf $W' EXIT
ok() { if eval "$2"; then print "통과 $1"; else print "실패 $1"; bad=1; fi }
printf 'host = 127.0.0.1\nport = 9\nusername = dummy\npassword = p\ntrusted-cert = %064d\nset-routes = 1\nhalf-internet-routes = 1\nset-dns = 0\npppd-use-peerdns = 0\n' 0 |
  env -i OPENSSL_CONF=$H/openssl.cnf $H/openfortivpn -c /dev/stdin > $W/out 2>&1
ok "실제 엔진이 설정을 모두 인식" '! grep -qi "bad " $W/out && grep -q "root privileges" $W/out'
O=$(brew --prefix openssl@4)/bin/openssl; P=$((20000 + $$ % 20000))
$O req -x509 -newkey rsa:2048 -nodes -keyout $W/k -out $W/c -days 2 -subj /CN=test 2>/dev/null
$O s_server -accept 127.0.0.1:$P -key $W/k -cert $W/c -quiet > $W/received 2>&1 & s=$!
for i in {1..30}; do nc -z 127.0.0.1 $P 2>/dev/null && break; sleep 0.1; done
want=$($O x509 -in $W/c -outform DER | shasum -a 256 | cut -d' ' -f1)
ok "앱의 지문 확인이 openssl과 같음, 미신뢰로 표시" '[[ $($T/probe 127.0.0.1 $P) == "$want false" ]]'
ok "닫힌 포트는 연결 실패" '[[ $($T/probe 127.0.0.1 9) == unreachable ]]'
exit $bad
