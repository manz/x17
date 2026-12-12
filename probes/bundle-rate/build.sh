#!/bin/sh
# Builds rate400.bin and rate1600.bin: the loop plus the own-all tail, as host
# replay lists (u32 run count; per run u32 addr, u32 len | width << 28, bytes).
set -eu
cd "$(dirname "$0")"
X=${X17:-../../zig-out/bin/x17}
for n in 400 1600; do
    sed "s/OUTER/$n/" rate.sm.in > "rate$n.sm"
    "$X" image -o "rate$n.x17i" "rate$n.sm"
    python3 -I replay.py "rate$n.x17i" "rate$n.bin"
done
