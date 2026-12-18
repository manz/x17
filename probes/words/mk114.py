"""Hundred-and-fourteenth round: dld 41580009 (s5 <- X:[A16], s0 <- Y:[e0]).

A longer program: A16 = 0x14AA with X:[0x14AA] = 4 (another load of it read 4), yet this dld left
s5 = -1 (0xFFFFFF) on silicon; x17 gives 4.  Candidates: a different address, a Y read into s5
(e0 = the latch, set by the ldi just before here), or arithmetic on the X value.
A16 = 0x300.  Y cells (through e1): 0x40 = 0x2222, 0x50 = 0xFFFF.  X cells (through A20):
0x300 = X, 0x2FF = 0x0AAA, 0x301 = 0x0BBB.  `ldi s2, #E` right before the dld sets e0 = E.
  x10_e40    X 0x10,  e0 0x40
  x123_e40   X 0x123, e0 0x40
  x10_e50    X 0x10,  e0 0x50
Slot 0 = s5 (4 bytes).

    python3 -I mk114.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

DLD = 0x41580009
CASES = (("x10_e40", 0x10, 0x40), ("x123_e40", 0x123, 0x40), ("x10_e50", 0x10, 0x50))


def kit(x, e0):
    w = K.seeds() + K.asm(*K.p_all(0), "ldi s9, #0x2222") + K.store(9, 0x40) + [K.NOP]
    w += K.asm("ldi s9, #-1") + K.store(9, 0x50) + [K.NOP]
    for a, v in ((0x300, x), (0x2FF, 0xAAA), (0x301, 0xBBB)):
        w += K.asm("lda A20, #%#x" % a, "ldi s9, #%#x" % v, "stx A20, s9") + [K.NOP]
    w += K.asm("lda A16, #0x300", "ldi s5, #0x777") + [K.NOP, K.NOP]
    w += K.asm("ldi s2, #%#x" % e0) + [DLD, K.NOP, K.NOP, K.NOP]
    return w + K.out_s(5, 0)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, x, e0) in enumerate(CASES, 1):
            K.write(out, name, kit(x, e0))
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out114"))
