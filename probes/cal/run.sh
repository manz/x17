#!/bin/zsh
# Calibration on silicon: one run, then dump 0x22020000..0x2203FFFF to cal.dump and grep the markers.
cd ${0:a:h}
python3 -I mk.py out || exit 1
B=${SHIRO:-shiro}
timeout 20 $B shell -c 'sm1run -R' >/dev/null 2>&1
timeout 60 $B put out/cal.bin /tmp/p.bin >/dev/null 2>&1
timeout 40 $B shell -c 'sm1run -H -r 0x22038E00 16 /tmp/p.bin' 2>&1
echo "X:0x280 $(timeout 10 $B mem peek --addr 0x22030A00 --size 4 2>&1 | tail -1)"
echo "X:0x210 $(timeout 10 $B mem peek --addr 0x22030840 --size 4 2>&1 | tail -1)"
timeout 20 $B shell -c 'sm1run -R' >/dev/null 2>&1
