#!/bin/zsh -f
# 공개하면 안 되는 내용이 커밋할 파일과 git 기록에 있는지 확인한다. 값은 출력하지 않고 위치만 알린다.
cd ${0:A:h}/..
bad=0
files=("${(@0)$(git ls-files -co --exclude-standard -z)}"); files=(${files:#})
for f in $files $(git log --all --name-only --format= 2>/dev/null | sort -u); do
  [[ $f == (*.conf|*.env*|*.pem|*.p12|*.key|*.log|PLAN.md|WORKLOG.md|AGENTS.md|CLAUDE.md) ]] && { print "공개 금지 파일: $f"; bad=1 }
done
# 이름과 찾을 형태. 문서용 주소(192.0.2.x, 198.51.100.x, 203.0.113.x)와 GitHub noreply 주소는 괜찮다.
patterns=(
  '사설 IP' '\b(10|172\.(1[6-9]|2[0-9]|3[01])|192\.168)(\.[0-9]{1,3}){2,3}\b'
  '이메일' '[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.(com|net|org|kr|io)\b'
  '사용자 폴더 경로' '/Users/[A-Za-z]'
  '인증서 지문' '\b([0-9a-fA-F]{2}:){19,31}[0-9a-fA-F]{2}\b|\b[0-9a-fA-F]{64}\b'
  '개인키나 토큰' 'BEGIN [A-Z ]*PRIVATE KEY|gh[pousr]_[A-Za-z0-9]{20}|github_pat_'
)
[[ -f .private-words ]] && while read -r w; do [[ -n $w ]] && patterns+=('비공개 단어' "$w"); done < .private-words
revs=($(git rev-list --all 2>/dev/null))
for name re in $patterns; do
  hits=$( { (( $#files )) && grep -nIiE -e "$re" -- $files; (( $#revs )) && git grep -nIiE -e "$re" $revs --; } 2>/dev/null | grep -v 'noreply\|scripts/check-public.sh' | cut -d: -f1-3 | sort -u)
  [[ -n $hits ]] && { print "$name:"; print -r -- $hits | sed -E 's/^([^:]*:[0-9]+|[0-9a-f]{40}:[^:]*).*/  \1/' | sort -u; bad=1 }
done
git log --all --format='%ae%n%ce' 2>/dev/null | sort -u | grep -v 'noreply' | grep -q . && { print "커밋 작성자에 noreply가 아닌 이메일이 있습니다."; bad=1 }
for f in ${(M)files:#*.png}; do strings -a $f | grep -qE '/Users/|<x:xmpmeta|Author' && { print "그림 메타데이터 확인 필요: $f"; bad=1 }; done
(( bad )) && { print "[중단] 공개 점검에 걸렸습니다."; exit 1 }
print "공개 점검 통과: 파일 ${#files}개"
