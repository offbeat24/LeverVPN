# 설치 스크립트를 임시 폴더로 돌리기 위한 공통 준비. 관리자 권한과 실제 시스템 위치를 쓰지 않는다. W를 먼저 정한다.
R=$W/r; TOOLS=$R/Library/PrivilegedHelperTools; D=$TOOLS/com.levervpn; A=$R/Applications/LeverVPN.app
mkdir -p $R/{Library/LaunchDaemons,Library/PrivilegedHelperTools,Applications,var/run}
cat > $W/stubs <<S
chown() { :; }
launchctl() { print -r -- "\$*" >> $W/launchctl; [[ \$1 == print && ! -e $W/unhealthy ]] && print "state = running"; [[ \$1 != bootout ]]; }
pgrep() { return 1; }
pkill() { print -r -- "\$*" >> $W/pkill; return 1; }
sudo() { :; }
sleep() { command sleep 0.02; }
S
ok() { if eval "$2"; then print "통과 $1"; else print "실패 $1"; bad=1; fi }
until_() { for i in {1..200}; do eval "$1" && return 0; command sleep 0.05; done; return 1 }
fake() { sed -i '' -e "s#/Library/PrivilegedHelperTools#$TOOLS#g; s#/Library/LaunchDaemons#$R/Library/LaunchDaemons#g; s#/Applications/#$R/Applications/#g; s#/var/run/#$R/var/run/#g; s#\$EUID == 0#1 == 1#; s#^export PATH=.*#source $W/stubs#" $@ }
# 스크립트만 가짜 루트용으로 바꾸고 버전을 정해 다시 서명한 앱을 만든다: app <폴더> <버전> <빌드>
app() {
  cp -R build/app-payload $1; fake $1/Contents/Resources/Components/*.sh
  plutil -replace CFBundleShortVersionString -string $2 $1/Contents/Info.plist; plutil -replace CFBundleVersion -string $3 $1/Contents/Info.plist
  codesign -f -s - -o runtime $1 2>/dev/null
}
cdhash() { codesign -dvvv $1 2>&1 | sed -n 's/^CDHash=//p' }
build() { plutil -extract CFBundleVersion raw $1/Contents/Info.plist }
