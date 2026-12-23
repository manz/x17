"""Two-hundred-and-fourteenth round: is 026003f7 4283ca00 8c0a0ac0 a hardware loop?

Kits 212 / 213: the ladder frame (the word, two slots, then a jump away) completes; the 69-slot
frame (the word, twelve nops, the readout) hangs whatever s / e / R hold.  Silicon's pass 2 after
the 84a00013 23ac6102 route had e12 3 and e10 0x2A70 + 3, with e7 <- Y[0x2869] = 3 loaded just before: a
loop over the following bundles, counted by e7, fits.  Each file: seeds, R1 .. R15 0, e7 as
below, p prog (p0..p4, p6, p8, p10, p12..p14); the word; then fifteen single-bundle markers,
R1 += 1 at +1 .. R15 += 1 at +15; then a jump to kit 177's 69-slot readout (R1 .. R15 are slots
13 .. 27).  Each Rk is how many times the bundle at +k ran.  Read 276 bytes.
  e7_3   e7 3
  e7_5   e7 5
  e7_1   e7 1

    python3 -I mk214.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk180  # noqa: E402
from mk175 import jmp17  # noqa: E402
from mk177 import readout  # noqa: E402
from mk212 import PROG_P, W026003F74283CA00  # noqa: E402

OUT = 0x100


def inc(k):
    return 0x40000007 | k << 22 | 14 << 17 | k << 13


def frame(e7):
    pre = ["rimm R%d, #0" % k for k in range(1, 16)] + ["lde e7, #%d" % e7, *mk180.p_lines(0, PROG_P)]
    w = K.seeds() + K.asm(*pre) + [K.NOP, K.NOP] + W026003F74283CA00 + [inc(k) for k in range(1, 16)]
    w += jmp17(OUT - len(w))
    assert len(w) <= OUT
    return w + [K.NOP] * (OUT - len(w)) + readout()


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, e7 in enumerate((3, 5, 1), 1):
            K.write(out, "e7_%d" % e7, frame(e7))
            f.write("%d e7_%d one 276\n" % (i, e7))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out214"))
