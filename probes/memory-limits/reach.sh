#!/bin/zsh
cd ${0:a:h}
B=${SHIRO:-shiro}
for r in 1 2; do for n in "$@"; do
  timeout 20 $B shell -c 'sm1run -R' >/dev/null 2>&1
  timeout 60 $B put r_$n.bin /tmp/p.bin >/dev/null 2>&1
  echo "== $n r$r"
  timeout 40 $B shell -c 'sm1run -H -r 0x22038F00 0xA0 /tmp/p.bin' 2>&1 | grep -E '^0x22038f|event' | sed -E 's/.*(event [^,]*\)).*/\1/'
  timeout 10 $B mem peek --addr 0x38500940 --size 4 2>&1 | tail -1; timeout 10 $B mem peek --addr 0x38500960 --size 8 2>&1 | tail -1
done; done
timeout 20 $B shell -c 'sm1run -R' >/dev/null 2>&1
