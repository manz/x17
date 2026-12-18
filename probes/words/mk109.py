"""Hundred-and-ninth round: does 1336's word set A11 <- #h[20:5] = 0x1A1A?

Kits 106-108: after the word, d72278f0 61648002 loaded s9 = 0x5000 whatever A11 held before it
(0x19EE / 0x19F0) and whatever X:[0x19C2] held; the word alone left A11 = 0x1A1A, and the kits'
unscrubbed X:[0x1A1A] held 0x5000.  9c034359's h[20:5] is 0x1A1A and 2 * S1[2:0] + h[31] = 11.
Here X:[0x1A1A] = 0x3333 and X:[0x1A1C] = 0x4444 are written first (A20), s5 0x263DD, s9 0x6015.
  ee_s9   A11 = 0x19EE; the word, d72278f0 61648002; Y:0x700/0x701 = s9 (out_s)
  f0_s9   A11 = 0x19F0; the same
  f0_A    A11 = 0x19F0; the word alone; Y:0x700 = A11 (via R6 / s10)
Read 4 bytes.  Expected: 0x3333, 0x3333, 0x1A1A (A11 + 0x2C would give 0x4444 / 0x1A1C).

    python3 -I mk109.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk107", os.path.join(HERE, "mk107.py"))
M107 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M107)
W336, W33A, copy_a = M107.W336, M107.W33A, M107.copy_a
CELLS = {0x1A1A: 0x3333, 0x1A1C: 0x4444}
CASES = (("ee_s9", 0x19EE, W33A + K.out_s(9, 0)), ("f0_s9", 0x19F0, W33A + K.out_s(9, 0)),
         ("f0_A", 0x19F0, copy_a(11) + K.store(10, K.YOUT)))


def kit(a11, body):
    w = K.seeds() + K.asm(*K.p_all(0))
    for a, v in CELLS.items():
        w += K.asm("lda A20, #%#x" % a, *K.load24(9, v), "stx A20, s9") + [K.NOP]
    w += K.asm(*K.load24(5, 0x263DD), *K.load24(9, 0x6015), "lda A11, #%#x" % a11, "lde e1, #0x80")
    assert len(body) + 4 <= 0x1C, len(body)
    return w + [K.NOP, K.NOP] + W336 + body + [K.NOP] * 8 + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, a11, body) in enumerate(CASES, 1):
            K.write(out, name, kit(a11, body))
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out109"))
