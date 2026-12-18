"""Eighty-sixth round: an AAC routine's counted repeat (0x18F6..0x1904).

0x18F6 lde e11, #0x7E; 0x18F7 00400010 a0076560; then three x18s, each e6 += 1, e11 -= 1, differing
in word 3 bits 22 / 21: 0x18F9 004180ee, 0x18FD 002180ee, 0x1901 000180ee (words 00000018 c9800020
.. 0c000101).  Silicon from e6 = 0x1451 ends e11 = 0xFFFD, e6 = 0x14D1: 0x1901 ran 0x7E times after
the others ran once.  Each file sets e6 = 0x1451, p all 0, runs the words, then slots 0..2 = e11,
e6, p1 (12 bytes).
  full      0x18F6..0x1904 as in the decoder
  full_10   the same with lde e11, #0x10
  no_bcc    without 0x18F7
  only1901  lde e11, #0x7B; 0x1901 alone
  only18f9  lde e11, #0x7B; 0x18F9 alone

    python3 -I mk86.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

BCC = [0x00400010, 0xA0076560]


def x18(w3):
    return [0x00000018, 0xC9800020, w3, 0x0C000101]


X18F9, X18FD, X1901 = x18(0x004180EE), x18(0x002180EE), x18(0x000180EE)


def kit(body):
    w = K.seeds() + K.asm(*K.p_all(0)) + K.asm("lde e6, #0x1451") + [K.NOP, K.NOP] + body + [K.NOP, K.NOP, K.NOP]
    return w + K.out_e(11, 0) + K.out_e(6, 1) + K.out_p(1, 2)


def main(out):
    os.makedirs(out, exist_ok=True)
    lde = lambda v: K.asm("lde e11, #%#x" % v)
    files = [
        ("full", lde(0x7E) + BCC + X18F9 + X18FD + X1901),
        ("full_10", lde(0x10) + BCC + X18F9 + X18FD + X1901),
        ("no_bcc", lde(0x7E) + X18F9 + X18FD + X1901),
        ("only1901", lde(0x7B) + X1901),
        ("only18f9", lde(0x7B) + X18F9),
    ]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, body) in enumerate(files, 1):
            K.write(out, "r18_" + name, kit(body))
            f.write("%d r18_%s one 12\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out86"))
