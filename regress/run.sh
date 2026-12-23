#!/bin/zsh
# run.sh X17_BIN [IMAGE_DIR]: plays every case in MD5 through `x17 play` and checks its PCM's
# MD5; exits 1 on any difference.  IMAGE_DIR (default: images/ beside this script) holds
# aac.x17i, mp3.x17i and alac.x17i.  `zig build regress` runs it on a ReleaseFast x17.  The
# cases play in parallel, one per core (REGRESS_JOBS overrides the count); results print in
# MD5 order.
set -u
zmodload zsh/parameter
X=$1; D=${0:A:h}; I=${2:-$D/images}
O=$(mktemp -d); trap 'rm -rf $O' EXIT
if command -v md5sum >/dev/null; then sum() { md5sum "$1" | cut -d' ' -f1; }; else sum() { md5 -q "$1"; }; fi
jobs_max=${REGRESS_JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)}

play_case() {
  local c=$1 args img
  case $c in
    *.mp3) args=(--mode 1); img=mp3 ;;
    *.aac_at) args=(--mode 0); img=aac ;;
    *) args=(${(z)$(<$D/$c.args)}); img=alac ;;
  esac
  $X play $args -p $D/$c.x17pkts -o $O/$c.s16 $I/$img.x17i >/dev/null 2>&1
}

while read -r want ref; do
  c=${ref%.ref.s16}
  # Counted in this shell: `$(jobs -r)` runs in a subshell, which has no jobs.
  while running=(${(M)jobstates:#running*}); (( $#running >= jobs_max )); do sleep 0.05; done
  play_case $c &
done < $D/MD5
wait

fail=0
while read -r want ref; do
  c=${ref%.ref.s16}
  if [[ -f $O/$c.s16 && $(sum $O/$c.s16) == $want ]]; then echo "$c ok"; else echo "$c DIFF"; fail=1; fi
done < $D/MD5
exit $fail
