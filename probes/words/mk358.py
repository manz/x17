"""Three-hundred-and-fifty-eighth round: a run of words run whole with its real exit.

Kit 356 ran the loop copy with 80000010 30f87c05's jump replaced and saw no store through e8; silicon's
route stores Y:0x13BA <- 1 (e8 = 0x13BA) somewhere between 00000003 00680000 .. and 00000003 09380020 ...  Here the words
caa0010b .. 40000005 are copied unchanged to q 10000012 a0020575 (the same address mod 0x400), so 80000010 30f87c05's
jump (1396: W - 0xFEA) lands at 0x4F9, where the out starts (tag 1); a fall-through past
40000005 runs the out with tag 2.  Before it: Y:0x13A8 .. 0x13C3 <- 0xA0 + i; seeds, p all P.
  r_P       the route's state at 00000003 00680000 ..: zero seeds but e4 = 1, e3 = 0x2EC9; R3 = 0.
  g_P       gen.py seeds (R3 = 0x3003, so e8 = 0x13BA + 0x3003 & 0xFFFF = 0x43BD: no marker
            under it; a store elsewhere still shows).
Out: Y:0x13A8 .. 0x13C3 (slots 0 .. 27), e8, e3, e4, e5, R3 (28 .. 32), tag (33).  Read 136
bytes.  Wipe first.

    python3 -I mk358.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk330 import zero_seeds  # noqa: E402
from mk356 import HEAD, LO, N  # noqa: E402

AT = 0x14CF
WORDS = HEAD + [0x80000010, 0x30F87C05, K.NOP, K.NOP]
LAND = AT + (0x18E3 - 0x18CF) - 0xFEA


def outs(tag):
    w = K.asm("ldi s10, #%d" % tag) + [K.NOP] + K.out_s(10, N + 5)
    for i in range(N):
        w += K.asm("lde e2, #%#x" % (LO + i)) + [K.NOP] * 3 + K.asm("ldy s9, e2") + [K.NOP, K.NOP]
        w += K.out_s(9, i)
    for j, k in enumerate((8, 3, 4, 5)):
        w += K.out_e(k, N + j)
    return w + K.out_r(3, N + 4) + K.asm("x17.halt")


def kit(route, p):
    w = []
    for i in range(N):
        w += K.asm("ldi s9, #%#x" % (0xA0 + i)) + [K.NOP] + K.store(9, LO + i) + [K.NOP]
    if route:
        w += zero_seeds() + K.asm("lde e4, #1", "lde e3, #0x2ec9")
    else:
        w += K.seeds()
    w += K.asm(*K.p_all(p)) + [K.NOP] * 3
    w += [0x4020000B | ((AT - len(w)) & 0xFFFF) << 5, K.NOP, K.NOP]
    assert len(w) <= LAND
    w += [K.NOP] * (LAND - len(w)) + outs(1)
    assert len(w) <= AT
    return w + [K.NOP] * (AT - len(w)) + WORDS + outs(2)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for name, route in (("r", True), ("g", False)):
            for p in (0, 1):
                i += 1
                K.write(out, "%s_%d" % (name, p), kit(route, p))
                f.write("%d %s_%d one 136\n" % (i, name, p))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out358"))
