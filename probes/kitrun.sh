#!/bin/zsh
# kitrun.sh DIR NBYTES [DIV] -- run DIR/*.bin twice each: engine reset, put, sm1run reading
# NBYTES of X from 0x22030A00 (X:0x280..), +0xC10 sampled twice and +0xA98, reset again.
# DIV, when given, is written to the sm1 clock divider 0x38501000 first and read back.
set -u
D=${1:a}; N=$2; DIV=${3:-}
B=${SHIRO:-shiro}
pk(){ timeout 10 $B mem peek --addr $1 --size 4 2>&1 | tail -1; }
if [[ -n $DIV ]]; then
  timeout 10 $B mem poke --addr 0x38501000 --value $DIV >/dev/null 2>&1
  echo "div 0x38501000 = $(pk 0x38501000)"
fi
for r in 1 2; do for f in $D/*.bin; do
  n=${f:t:r}
  timeout 20 $B shell -c 'sm1run -R' >/dev/null 2>&1
  timeout 60 $B put $f /tmp/p.bin >/dev/null 2>&1
  o=$(timeout 40 $B shell -c "sm1run -H -r 0x22030A00 $N /tmp/p.bin" 2>&1 | tr '\n' ' ')
  echo "$n r$r: $o | c10 $(pk 0x38500C10) $(pk 0x38500C10) a98 $(pk 0x38500A98)"
done; done
timeout 20 $B shell -c 'sm1run -R' >/dev/null 2>&1
