#!/bin/zsh -f
# scripts/release.sh가 만든 dist를 GitHub Releases에 공개로 올리고, 로그인 없이 다시 받아 확인한다.
# 사용법: publish.sh [--check]   --check는 올리기 전 확인만 한다.
set -e -o pipefail
cd ${0:A:h}/..
stop() { print "[중단] $1"; exit 1 }
REPO=offbeat24/LeverVPN; D=$PWD/dist
v=$(plutil -extract CFBundleShortVersionString raw scripts/Info.plist); tag=v$v
e=($D/openfortivpn-*-source.tar.gz(N)); files=($D/LeverVPN-$v.dmg $D/LeverVPN-$v.zip $D/latest.json $e)
[[ $#e == 1 ]] || stop "먼저 scripts/release.sh를 실행하세요."
for f in $files; do [[ -s $f ]] || stop "배포 파일이 없습니다: ${f:t}"; done
[[ -z $(git status --porcelain) ]] || stop "커밋하지 않은 변경이 있습니다."
[[ $1 == --check || $(git rev-parse HEAD) == $(git ls-remote origin refs/heads/main | cut -f1) ]] || stop "GitHub의 코드와 이 폴더의 코드가 다릅니다."
scripts/check-public.sh
build/release-tool verify $D/latest.json $D/LeverVPN-$v.zip
engine=${${e[1]:t}#openfortivpn-}; engine=${engine%-source.tar.gz}
notes=$(sed "s/@VERSION@/$v/g; s/@ENGINE@/$engine/g" scripts/release-notes.md); notes=${notes//@CHANGES@/$(git log -1 --format=%s)}
[[ $1 == --check ]] && { print "올릴 준비가 됐습니다: $tag"; print -l ${files:t}; exit }
gh release view $tag -R $REPO >/dev/null 2>&1 && stop "$tag 릴리스가 이미 있습니다."
gh release create $tag $files -R $REPO --target $(git rev-parse HEAD) --title "LeverVPN $v" --notes "$notes"
print "로그인 없이 다시 받아 확인합니다."
W=$(mktemp -d); trap 'rm -rf $W' EXIT
for f in $files; do
  curl -fsSL --retry 5 --retry-delay 3 --retry-all-errors -o $W/${f:t} https://github.com/$REPO/releases/latest/download/${f:t}
  cmp -s $f $W/${f:t} || stop "올라간 파일이 다릅니다: ${f:t}"
done
build/release-tool verify $W/latest.json $W/LeverVPN-$v.zip
print "게시했습니다: https://github.com/$REPO/releases/tag/$tag"
