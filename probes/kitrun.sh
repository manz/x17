#!/bin/zsh
# kitrun.sh DIR NBYTES -- run DIR/*.bin twice each: engine reset, put, sm1run reading NBYTES of Y
# from 0x22038E00 (Y:0x700.., two halfwords a result: bits 15:0, then 23:8), +0xC10 sampled
# twice and +0xA98, reset again.  sm1run pins the CPU level, and with it the sm1 divider.
set -u
D=${1:a}; N=$2
B=${SHIRO:-shiro}
pk(){ timeout 10 $B mem peek --addr $1 --size 4 2>&1 | tail -1; }
for r in 1 2; do for f in $D/*.bin; do
  n=${f:t:r}
  timeout 20 $B shell -c 'sm1run -R' >/dev/null 2>&1
  timeout 60 $B put $f /tmp/p.bin >/dev/null 2>&1
  o=$(timeout 40 $B shell -c "sm1run -H -r 0x22038E00 $N /tmp/p.bin" 2>&1 | tr '\n' ' ')
  echo "$n r$r: $o | c10 $(pk 0x38500C10) $(pk 0x38500C10) a98 $(pk 0x38500A98)"
done; done
timeout 20 $B shell -c 'sm1run -R' >/dev/null 2>&1
