#!/bin/zsh
# each run: engine reset, probe, then +0xC10 (pc) and +0xA98 sampled twice, reset again.
cd ${0:a:h}
B=${SHIRO:-shiro}
pk(){ timeout 10 $B mem peek --addr $1 --size 4 2>&1 | tail -1; }
for r in 1 2; do for e in "$@"; do
  timeout 20 $B shell -c 'sm1run -R' >/dev/null 2>&1
  timeout 60 $B put e$e.bin /tmp/p.bin >/dev/null 2>&1
  o=$(timeout 40 $B shell -c 'sm1run -H -r 0x22038E00 10 /tmp/p.bin' 2>&1 | grep -E '^0x22038e00|event' | sed -E 's/.*(event [^,]*\)).*/\1/' | tr '\n' ' ')
  echo "E=$e r$r: $o | c10 $(pk 0x38500C10) $(pk 0x38500C10) a98 $(pk 0x38500A98)"
done; done
timeout 20 $B shell -c 'sm1run -R' >/dev/null 2>&1
