"""Hundred-and-seventeenth round: 1348's word, the tst in its first delay slot, the x0e in its second.

In a longer program: a0200017 60300002 80202004 (s1 <- R1, jump q + 0xA), then 43a00012 32080010
(a tst: p9 <- latch - 2 <= 0) and 00a0000e 00041002 (A4 <- #0, 1309) in its two delay slots.
Silicon with R1 = 2: p9 = 1 and A4 = 1 at the landing (x17: A4 0).  1326's runs had p9 = 0 from
R1 = 0 / 0x11.  The same three bundles here, A4 = 0x300 and p all 0 before; at the landing:
slot 0 = p9, slot 1 = A4 (via R6 / s10).  Read 8 bytes.
  r0, r2, r3, r11   R1 = 0, 2, 3, 0x11
  r2_no_x0e         R1 = 2, a nop in the second slot (does the tst itself move A4?)

    python3 -I mk117.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORD = [0xA0200017, 0x60300002, 0x80202004]
TST = [0x43A00012, 0x32080010]
X0E = [0x00A0000E, 0x00041002]
CASES = (("r0", 0, True), ("r2", 2, True), ("r3", 3, True), ("r11", 0x11, True), ("r2_no_x0e", 2, False))


def copy_p(k):
    return [0x9D82942E, 0x00240006 | k << 24, K.NOP]


def copy_a(k):
    return [k << 28 | 0x01500017, 0x40000000, 0x400000C0, K.NOP, 0x2D45D9CF, 0x20000202, K.NOP]


def kit(r1, x0e):
    w = K.seeds() + K.asm(*K.p_all(0), "lda A4, #0x300", "rimm R1, #%#x" % r1) + [K.NOP, K.NOP]
    q0 = len(w)
    w += WORD + TST + (X0E if x0e else [K.NOP, K.NOP])
    assert len(w) <= q0 + 0xA
    w += [K.NOP] * (q0 + 0xA - len(w))
    return w + copy_p(9) + K.out_s(12, 0) + copy_a(4) + K.out_s(10, 1)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, r1, x0e) in enumerate(CASES, 1):
            K.write(out, name, kit(r1, x0e))
            f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out117"))
