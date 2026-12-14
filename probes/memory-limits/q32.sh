#!/bin/zsh
cd ${0:a:h}
B=${SHIRO:-shiro}
for r in 1 2; do for n in ctl raised; do
  timeout 20 $B shell -c 'sm1run -R' >/dev/null 2>&1
  timeout 60 $B put q32$n.bin /tmp/p.bin >/dev/null 2>&1
  o=$(timeout 40 $B shell -c 'sm1run -H -r 0x2203DE00 0x22 /tmp/p.bin' 2>&1 | grep -E '^0x2203de|event' | sed -E 's/.*(event [^,]*\)).*/\1/' | tr '\n' ' ')
  y=
  t=$(timeout 10 $B mem peek --addr 0x38500960 --size 8 2>&1 | tail -1)
  echo "$n r$r: $o | Y2F00/3400: $(echo $y | tr '\n' ' ') | e10/11 now: $t"
done; done
timeout 20 $B shell -c 'sm1run -R' >/dev/null 2>&1
