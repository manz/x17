"""Hundred-and-eighth round: where does d72278f0 61648002's s9 come from after 1336's word?

Kits 106 / 107: after 1336's word, d72278f0 61648002 left s9 = 0x5000 = X:[0x19C2]'s preset
whatever A11 held (0x19EE / 0x19F0; the word itself moved A11 by +0x2C).  Without the word it loads
X:[A11].  Is it X:[0x19C2] (through some A), or 0x5000 from elsewhere?  State as kit 106 except
the X cells and the A that writes them:
  v3333     X:[0x19C2] = 0x3333 (through A20); other cells as kit 106 (no 0a00002c cell)
  none      X:[0x19C2] not written (0x19EE.. as kit 106)
  a21       X:[0x19C2] = 0x5000 through A21; then A20 = 0x19D0 with X:[0x19D0] = 0x4444
Each: the word, d72278f0 61648002, Y:0x700 = s9[15:0], Y:0x701 = s9 >> 8 (out_s).  Read 4 bytes.

    python3 -I mk108.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk106", os.path.join(HERE, "mk106.py"))
M106 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M106)
W336, W33A = M106.W336, M106.W33A
BASE = [(20, 0x19EE, 0x6015), (20, 0x19EF, 0x2603F), (20, 0x19F0, 0x76044), (20, 0x19F1, 0x1D048)]
CASES = (("v3333", BASE + [(20, 0x19C2, 0x3333)]), ("none", BASE),
         ("a21", BASE + [(21, 0x19C2, 0x5000), (20, 0x19D0, 0x4444)]))


def kit(cells):
    w = K.seeds() + K.asm(*K.p_all(0))
    for a_reg, a, v in cells:
        w += K.asm("lda A%d, #%#x" % (a_reg, a), *K.load24(9, v), "stx A%d, s9" % a_reg) + [K.NOP]
    w += K.asm(*K.load24(5, 0x263DD), *K.load24(9, 0x6015), "lda A11, #0x19ee", "lde e1, #0x80")
    body = W33A + K.out_s(9, 0)
    assert len(body) + 4 <= 0x1C, len(body)
    return w + [K.NOP, K.NOP] + W336 + body + [K.NOP] * 8 + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, cells) in enumerate(CASES, 1):
            K.write(out, name, kit(cells))
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out108"))
