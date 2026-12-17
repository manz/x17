#!/bin/zsh
# run.sh X17_BIN [IMAGE_DIR]: plays every case in MD5 through `x17 play` and checks its PCM's
# MD5; exits 1 on any difference.  IMAGE_DIR (default: images/ beside this script) holds
# aac.x17i, mp3.x17i and alac.x17i.  `zig build regress` runs it on a ReleaseFast x17.
set -u
X=$1; D=${0:A:h}; I=${2:-$D/images}
O=$(mktemp -d); trap 'rm -rf $O' EXIT
if command -v md5sum >/dev/null; then sum() { md5sum "$1" | cut -d' ' -f1; }; else sum() { md5 -q "$1"; }; fi
fail=0
while read -r want ref; do
  c=${ref%.ref.s16}
  case $c in
    *.mp3) args=(--mode 1); img=mp3 ;;
    *.aac_at) args=(--mode 0); img=aac ;;
    *) args=(${(z)$(<$D/$c.args)}); img=alac ;;
  esac
  $X play $args -p $D/$c.x17pkts -o $O/$c.s16 $I/$img.x17i >/dev/null 2>&1
  if [[ -f $O/$c.s16 && $(sum $O/$c.s16) == $want ]]; then echo "$c ok"; else echo "$c DIFF"; fail=1; fi
done < $D/MD5
exit $fail
