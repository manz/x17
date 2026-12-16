"""P3: is the x00 doubling selector (841, 842) a repeat count?

An x00 with w2[17:14] = 1, w4[4:1] = 2 and w5[3] = 1 made the x18 class-000 step + store and
ystm bundles run twice until the run halted; rop and x17.styi ran once (842).  This sweeps
w4[4:1] = 0..15 and w2[17:14] = 0..15 around that point, plus w5[3] = 0.

Each file: seeds, the x00 (all other bits 0, as x17's 842 test), then the counters
  x18.eagu e2, e2, #2 once      (class 000, +1 a run: e2 1020 -> 1021 single, 1022 doubled)
  x18.eagu e3, e3, #2 three times (1030 -> 1033 single, 1036 doubled, 1039 tripled ...)
  rop s0, R1, e0, R1, #0xe once (R1 3001 -> 3002; measured single under 842)
then slots 0 e2, 1 e3, 2 R1 (kitlib: Y:0x700 + 2 slot, 0x701 + 2 slot).  A repeat count n shows as e2 = 1020 + n, e3 = 1030 + 3n.

    python3 -I mk.py OUTDIR
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import kitlib as K  # noqa: E402


def sel(w2f, w4f, w5b):
    return [0, 0, w2f << 14, 0, w4f << 1, w5b << 3, 0]


def words(x00):
    w = K.seeds() + [K.NOP, K.NOP] + x00
    w += K.asm("x18.eagu e2, e2, #2", "x18.eagu e3, e3, #2", "x18.eagu e3, e3, #2", "x18.eagu e3, e3, #2",
               "rop s0, R1, e0, R1, #0xe") + [K.NOP, K.NOP]
    return w + K.out_e(2, 0) + K.out_e(3, 1) + K.out_r(1, 2)


def main(out):
    os.makedirs(out, exist_ok=True)
    v = {}
    for f in range(16):
        v["w4_%02d" % f] = (1, f, 1)
    for f in range(16):
        if f != 1:
            v["w2_%02d" % f] = (f, 2, 1)
    v["w5_0"] = (1, 2, 0)
    lines = ["# P3 x00-double: slots 0 e2, 1 e3, 2 R1; read 12 bytes",
             "# x17 (842): only w2[17:14] = 1, w4[4:1] = 2, w5[3] = 1 doubles; every other file runs single",
             "# a field that sets a count n: e2 = 1020 + n, e3 = 1030 + 3n; R1 = 3002 always (rop single)"]
    for name, f in v.items():
        K.write(out, name, words(sel(*f)))
        n = 2 if f == (1, 2, 1) else 1
        lines.append("%-6s w2[17:14]=%2d w4[4:1]=%2d w5[3]=%d  expect e2 %04x e3 %04x R1 3002"
                     % (name, f[0], f[1], f[2], 0x1020 + n, 0x1030 + 3 * n))
    with open(os.path.join(out, "EXPECT"), "w") as f:
        f.write("\n".join(lines) + "\n")


main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "out"))
