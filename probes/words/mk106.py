"""Hundred-and-sixth round: what does 1336's word itself do to s5, s9 and p10?

Kit 105: with 1336's word in front of d72278f0 61648002 and 1337's counted jump, s5 took += 0x6015
(the old s9), s9 ended 0x5000 = X:[0x19C2] = X:[A11 - 0x2C] (w4 = 0x2C), and the counted jump ran
from p10 = 1; without the word, x17's values.  Kit 103: the body ran once.  Reading: the word does
s5 += s9, s9 <- X:[A11 - w4] (landing after the next bundle's own s9 load) and p10 <- 1.
State as kit 105 (s5 0x263DD, s9 0x6015, A11 0x19EE, e1 0x80, p all 0, X:[0x19EE..] 6015 2603F
76044 1D048, X:[0x19C2] = 0x5000, X:[0x19C4] = 0x4444), then:
  alone      the word, then the stores
  alone_a11  the same with A11 = 0x19F0 (A11 - 0x2C = 0x19C4 holds 0x4444)
  with_33a   the word, d72278f0 61648002, then the stores
Stores inside the body (before q + 0x1C): Y:0x700 = s5[15:0], Y:0x701 = s9[15:0], Y:0x702 = p10.
Read 6 bytes.  Expected (reading above): alone c3f2 5000 1; alone_a11 c3f2 4444 1; with_33a
c3f2 5000 1.

    python3 -I mk106.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W336 = [0x9C034359, 0x00080595, 0x52000110, 0x0000002C]
W33A = [0xD72278F0, 0x61648002]
XCELLS = {0x19EE: 0x6015, 0x19EF: 0x2603F, 0x19F0: 0x76044, 0x19F1: 0x1D048, 0x19C2: 0x5000, 0x19C4: 0x4444}


def copy_p(k):
    """s12 <- p_k (out_p's copy; writes A13)."""
    return [0x9D82942E, 0x00240006 | k << 24, K.NOP]


def kit(a11, extra):
    w = K.seeds() + K.asm(*K.p_all(0))
    for a, v in XCELLS.items():
        w += K.asm("lda A20, #%#x" % a, *K.load24(9, v), "stx A20, s9") + [K.NOP]
    w += K.asm(*K.load24(5, 0x263DD), *K.load24(9, 0x6015), "lda A11, #%#x" % a11, "lde e1, #0x80")
    w += [K.NOP, K.NOP]
    tail = extra + K.store(5, K.YOUT) + K.store(9, K.YOUT + 1) + copy_p(10) + K.store(12, K.YOUT + 2)
    assert 4 + len(tail) <= 0x1C, len(tail)
    return w + W336 + tail + [K.NOP] * 8 + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, a11, extra) in enumerate((("alone", 0x19EE, []), ("alone_a11", 0x19F0, []), ("with_33a", 0x19EE, W33A)), 1):
            K.write(out, name, kit(a11, extra))
            f.write("%d %s one 6\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out106"))
