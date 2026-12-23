"""Three-hundred-and-fifty-seventh round: do 80000010 30f87c05 or 4400040d + 0x8FA store through e8.

Silicon's packet 0 writes Y:0x13BA <- 1 (and nothing else in Y:0x13A9 .. 0x13CA) between 00000003 00680000 ..
and 00000003 09380020 .., with every checked register as x17 has it; the loop copy (kit 356) never stored
through e8, but it replaced 80000010 30f87c05's jump.  Frame: Y:0x900 .. 0x907 <- 0xA0 .. 0xA7, gen.py
seeds but e8 = 0x904 (s / R / A nonzero, so a stored value names its source), p all P, then
the words at W; the landing L and the fall-through both run the out with a path tag.
  e_P       80000010 30f87c05 80000010 30f87c05 at W 0x1300; 1396 lands it at W - 0xFEA = L 0x316.
  f_P       4400040d (4400040d, ptst) alone at W 0x1300: it never jumps (L unused).
  g_0       45e001eb (45e001eb, jmp mode 15 on p1) alone with p all 0: falls through.  Taken, a mode-15
            jump arms the halt deadline (1247), which the long out would hit: not run taken.
Out: Y:0x900 .. 0x907 (slots 0 .. 7), e8 (8), tag (9: 1 landed at L, 2 fell through).  Read
40 bytes.  Wipe first.

    python3 -I mk357.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

BASE, W = 0x900, 0x1300
CASES = {"e": ([0x80000010, 0x30F87C05], W - 0xFEA),
         "f": ([0x4400040D], W + 0x40),
         "g": ([0x45E001EB], W + 0x40)}


def outs(tag):
    w = K.asm("ldi s10, #%d" % tag) + [K.NOP] + K.out_e(8, 8)
    for i in range(8):
        w += K.asm("lde e2, #%#x" % (BASE + i)) + [K.NOP] * 3 + K.asm("ldy s9, e2") + [K.NOP, K.NOP]
        w += K.out_s(9, i)
    return w + K.out_s(10, 9) + K.asm("x17.halt")


def kit(case, p):
    word, land = CASES[case]
    w = []
    for i in range(8):
        w += K.asm("ldi s9, #%#x" % (0xA0 + i)) + [K.NOP] + K.store(9, BASE + i) + [K.NOP]
    w += K.seeds() + K.asm(*K.p_all(p), "lde e8, #%#x" % (BASE + 4)) + [K.NOP] * 3
    w += [0x4020000B | ((W - len(w)) & 0xFFFF) << 5, K.NOP, K.NOP]
    if land < W:
        assert len(w) <= land
        w += [K.NOP] * (land - len(w)) + outs(1)
        assert len(w) <= W
        w += [K.NOP] * (W - len(w)) + word + [K.NOP] * 4 + outs(2)
    else:
        w += [K.NOP] * (W - len(w)) + word + [K.NOP] * 4
        far = land + len(outs(1)) + 0x10
        w += [0x4020000B | ((far - len(w)) & 0xFFFF) << 5, K.NOP, K.NOP]
        assert len(w) <= land
        w += [K.NOP] * (land - len(w)) + outs(1)
        w += [K.NOP] * (far - len(w)) + outs(2)
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for case in CASES:
            for p in ((0,) if case == "g" else (0, 1)):
                i += 1
                K.write(out, "%s_%d" % (case, p), kit(case, p))
                f.write("%d %s_%d one 40\n" % (i, case, p))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out357"))
