"""Thirty-fifth round: what a one-syllable stx stores.

A decoder's `stx A8, s1` (4031400a) in a br's delay slot stored 2 on silicon with s1 = 0 and
R1 = 2.  Here s and R differ: X:[addr] = 0x5A5A before; slot 0 = X:[addr] after (x03.tap0 through
A20), slot 1 = A8 / A16 after.  Read 8 bytes.
  stx8_plain    A8 = 0x1500, s1 = 0x111, R1 = 0x222; the stx alone
  stx8_br       the same as delay slot 1 of a taken `br #0, #4` (nop in slot 2)
  stx16_plain   4036800a (stx A16, s6): A16 = 0x1501, s6 = 0x666, R6 = 0x6006
  stx16_br      the same in a br's delay slot

    python3 -I mk35.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

BR4 = 0x00002008  # br #0, #4: p0, q + 4


def file(word, a, addr, s, sv, r, rv, in_br):
    w = K.seeds() + K.asm("lda A20, #%#x" % addr, "ldi s9, #0x5a5a", "stx A20, s9")
    w += K.asm("lda A%d, #%#x" % (a, addr), "ldi s%d, #%#x" % (s, sv), "rimm R%d, #%#x" % (r, rv)) + [K.NOP, K.NOP]
    w += ([BR4, word, K.NOP, K.NOP] if in_br else [word]) + [K.NOP, K.NOP]
    w += K.asm("lda A20, #%#x" % addr, "x03.tap0 s9, #20, s0, s0, s0") + [K.NOP] + K.store(9, K.YOUT) + [K.NOP]
    if a <= 15:
        w += K.out_a(a, 1)
    return K.program(w)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("stx8_plain", 0x4031400A, 8, 0x1500, 1, 0x111, 1, 0x222, False),
             ("stx8_br", 0x4031400A, 8, 0x1500, 1, 0x111, 1, 0x222, True),
             ("stx16_plain", 0x4036800A, 16, 0x1501, 6, 0x666, 6, 0x6006, False),
             ("stx16_br", 0x4036800A, 16, 0x1501, 6, 0x666, 6, 0x6006, True)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, *args) in enumerate(files, 1):
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(file(*args))
            f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out35"))
