#!/bin/zsh -f
# 서로 독립인 테스트를 동시에 실행한다. 먼저 scripts/build.sh로 빌드해야 한다.
cd ${0:A:h}/..
T=$PWD/build/test; W=$(mktemp -d); trap 'rm -rf $W' EXIT
$T/unit $W $T/openfortivpn > $W/1 2>&1 & a=$!
Tests/xpc.sh > $W/2 2>&1 & b=$!
Tests/engine.sh > $W/3 2>&1 & c=$!
Tests/install.sh > $W/4 2>&1 & d=$!
{ $T/widget $T 2>&1 && print "통과 위젯 화면 그리기" } > $W/5 & e=$!
Tests/update.sh > $W/6 2>&1 & f=$!
$T/settings com.levervpn.test.settings.$$ > $W/7 2>&1 & g=$!
# 배포 스크립트는 공개 저장소에 넣지 않는다.
{ [[ ! -f Tests/deploy.sh ]] || Tests/deploy.sh } > $W/8 2>&1 & h=$!
$T/reconnect com.levervpn.test.reconnect.$$ > $W/9 2>&1 & i=$!
bad=0; for p in $a $b $c $d $e $f $g $h $i; do wait $p || bad=1; done
cat $W/[1-9]; exit $bad
