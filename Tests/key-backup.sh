#!/bin/zsh -f
# 서명 키 백업과 되살리기를 일회용 키와 임시 Keychain 두 개(이전 Mac, 새 Mac)로 시험한다.
# 진짜 서명 키와 로그인 Keychain은 읽지 않는다. 임시 Keychain을 만들기 때문에 평소 테스트에는 넣지 않고 따로 실행한다.
cd ${0:A:h}/..
[[ -d /Library/Developer/CommandLineTools ]] && export DEVELOPER_DIR=/Library/Developer/CommandLineTools
umask 077
W=$(mktemp -d); W=${W:A}; bad=0
state() { security list-keychains -d user; security default-keychain -d user }
before=$(state)
trap 'for k in $W/old.keychain-db $W/new.keychain-db; do [[ -e $k ]] && security delete-keychain $k; done; rm -rf $W' EXIT
ok() { if eval "$2"; then print "통과 $1"; else print "실패 $1"; bad=1; fi }

# 스크립트는 그대로 쓰고, 도구만 임시 Keychain과 시험용 공개키를 보게 바꾼다. 화면에 창이 뜨지 않게 한다.
mkdir -p $W/m/scripts/release-tool $W/m/Sources/Shared $W/bin
cp scripts/backup-key.sh $W/m/scripts/; cp Sources/Shared/Update.swift $W/m/Sources/Shared/
{
  print 'import Foundation\nimport Security\nSecKeychainSetUserInteractionAllowed(false)\nvar opened: SecKeychain?\nguard SecKeychainOpen(ProcessInfo.processInfo.environment["LEVER_KC"]!, &opened) == errSecSuccess, let box = opened else { exit(9) }'
  sed -e 's/SecItemCopyMatching(query\.merging(\[/SecItemCopyMatching(query.merging([kSecMatchSearchList: [box], /' -e 's/SecItemAdd(query\.merging(\[/SecItemAdd(query.merging([kSecUseKeychain: box, /' \
      -e 's/UpdateConfig\.publicKey/Data(base64Encoded: ProcessInfo.processInfo.environment["LEVER_PUB"]!)!/' scripts/release-tool/main.swift
} > $W/m/scripts/release-tool/main.swift
[[ $(grep -c 'kSecMatchSearchList: \[box\]' $W/m/scripts/release-tool/main.swift) == 1 && $(grep -c 'kSecUseKeychain: box' $W/m/scripts/release-tool/main.swift) == 2 ]] || { print "실패 시험 준비"; exit 1 }
swiftc -swift-version 5 -suppress-warnings -o $W/tool $W/m/Sources/Shared/Update.swift $W/m/scripts/release-tool/main.swift || exit 1
# 매번 같은 도구를 쓰도록 스크립트 안의 컴파일은 복사로 대신한다.
print '#!/bin/zsh -f\nwhile [[ $# -gt 0 ]]; do [[ $1 == -o ]] && { cp '$W/tool' $2; exit }; shift; done; exit 1' > $W/bin/swiftc; chmod +x $W/bin/swiftc
for k in old new; do security create-keychain -p test $W/$k.keychain-db; security unlock-keychain -p test $W/$k.keychain-db; done
old() { LEVER_KC=$W/old.keychain-db "$@" }; new() { LEVER_KC=$W/new.keychain-db "$@" }
cat > $W/typed.py <<'PY'
import os, pty, select, sys, time
pid, fd = pty.fork()
if pid == 0: os.execvp(sys.argv[1], sys.argv[1:])
seen, end = b"", time.time() + 15
while time.time() < end:
    if not select.select([fd], [], [], 0.2)[0]: continue
    try: d = os.read(fd, 4096)
    except OSError: break
    if not d: break
    os.write(1, d); seen += d
    if b"password:" in seen:
        seen = b""; time.sleep(0.1); os.write(fd, os.environ["PW"].encode() + b"\n")
else:
    os.kill(pid, 9); print("시간 초과"); sys.exit(97)
sys.exit(os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1]) & 255)
PY
# 사람이 암호를 입력하는 것과 같게 터미널 입력으로 넣는다: typed <암호> <명령...>
typed() {
  PW=$1 PATH=$W/bin:$PATH python3 $W/typed.py "${@:2}"
}
S=$W/m/scripts/backup-key.sh; B=$W/backup.levervpn-key; P1="시험 암호 1"; P2="wrong-password"

export LEVER_PUB=$(old $W/tool keygen)
secret=$(old $W/tool export | cat)
old typed $P1 $S $B > $W/1 2>&1; ok "이전 Mac에서 백업" '[[ $? == 0 && -s $B ]] || { cat $W/1; false; }'
[[ -s $B ]] || exit 1
ok "백업 파일은 암호화되어 있고 키가 그대로 보이지 않음" '[[ ${#secret} == 44 && $(head -c 8 $B) == Salted__ ]] && ! grep -qaF -- "$secret" $B && ! LC_ALL=C grep -qaF -- "$secret" $W/1'
ok "본인만 읽을 수 있음" '[[ $(stat -f %Lp $B) == 600 ]]'
old typed $P1 $S $B > $W/2 2>&1; ok "이미 있는 백업 파일을 덮어쓰지 않음" '[[ $? != 0 ]] && grep -q "같은 이름의 파일" $W/2'

new typed $P2 $S --restore $B > $W/3 2>&1; ok "틀린 암호 거부" '[[ $? != 0 ]] && grep -qE "bad decrypt|백업을 읽지 못했습니다" $W/3 && ! new $W/tool public 2>/dev/null'
# 손상 위치마다 거부되는지 본다: 머리, 가운데, 끝, 잘린 파일
n=$(stat -f %z $B); r=0
for at in 3 12 20 40 $((n - 1)); do
  cp $B $W/bad.levervpn-key; python3 -c 'import sys; p,i=sys.argv[1],int(sys.argv[2]); d=bytearray(open(p,"rb").read()); d[i]^=1; open(p,"wb").write(d)' $W/bad.levervpn-key $at
  new typed $P1 $S --restore $W/bad.levervpn-key > $W/4 2>&1 && { r=1; print "손상 위치 $at"; }
done
head -c $((n - 16)) $B > $W/bad.levervpn-key; new typed $P1 $S --restore $W/bad.levervpn-key > $W/4 2>&1 && r=1
ok "손상되거나 잘린 파일 거부" '[[ $r == 0 ]] && ! new $W/tool public 2>/dev/null'
LEVER_PUB=$(print -n 0123456789abcdef0123456789abcdef | base64) new typed $P1 $S --restore $B > $W/5 2>&1; ok "앱의 공개키와 짝이 아닌 키 거부" '[[ $? != 0 ]] && grep -q "짝이 맞지 않습니다" $W/5 && ! new $W/tool public 2>/dev/null'

new typed $P1 $S --restore $B > $W/6 2>&1; ok "새 Mac에서 되살리기" '[[ $? == 0 && $(new $W/tool public) == $LEVER_PUB ]] || { cat $W/6; false; }'
new typed $P1 $S --restore $B > $W/7 2>&1; ok "이미 있는 키를 덮어쓰지 않음" 'grep -q "서명 키가 이미 있습니다" $W/7 && [[ $(new $W/tool public) == $LEVER_PUB ]]'

print "배포 파일" > $W/LeverVPN-9.9.zip
h=0123456789abcdef0123456789abcdef01234567
new $W/tool sign $W/LeverVPN-9.9.zip 9.9 99 $h 14.0 $W/latest.json; ok "되살린 키로 서명한 업데이트를 앱과 같은 방법으로 확인" '[[ $? == 0 ]] && new $W/tool verify $W/latest.json $W/LeverVPN-9.9.zip >/dev/null'
print x >> $W/LeverVPN-9.9.zip; ok "서명 뒤 바뀐 파일은 거부" '! new $W/tool verify $W/latest.json $W/LeverVPN-9.9.zip 2>/dev/null'

for k in old new; do security delete-keychain $W/$k.keychain-db; done
ok "사용자의 Keychain 목록과 기본값이 그대로" '[[ $(state) == $before ]]'
exit $bad
