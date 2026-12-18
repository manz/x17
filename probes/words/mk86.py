"""Eighty-sixth round: do three x18s that count e11 down repeat, and which one?

lde e11, #0x7E; a bcc 00400010 a0076560; then three x18s, each e6 += 1, e11 -= 1, differing in
word 3 bits 22 / 21: A 004180ee, B 002180ee, C 000180ee (words 00000018 c9800020 .. 0c000101).
Each file sets e6 = 0x1451, p all 0, runs the words, then slots 0..2 = e11, e6, p1 (12 bytes).
  full      lde e11, #0x7E; bcc; A; B; C
  full_10   the same with lde e11, #0x10
  no_bcc    without the bcc
  onlyc  lde e11, #0x7B; C alone
  onlya  lde e11, #0x7B; A alone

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


XA, XB, XC = x18(0x004180EE), x18(0x002180EE), x18(0x000180EE)


def kit(body):
    w = K.seeds() + K.asm(*K.p_all(0)) + K.asm("lde e6, #0x1451") + [K.NOP, K.NOP] + body + [K.NOP, K.NOP, K.NOP]
    return w + K.out_e(11, 0) + K.out_e(6, 1) + K.out_p(1, 2)


def main(out):
    os.makedirs(out, exist_ok=True)
    lde = lambda v: K.asm("lde e11, #%#x" % v)
    files = [
        ("full", lde(0x7E) + BCC + XA + XB + XC),
        ("full_10", lde(0x10) + BCC + XA + XB + XC),
        ("no_bcc", lde(0x7E) + XA + XB + XC),
        ("onlyc", lde(0x7B) + XC),
        ("onlya", lde(0x7B) + XA),
    ]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, body) in enumerate(files, 1):
            K.write(out, "r18_" + name, kit(body))
            f.write("%d r18_%s one 12\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out86"))
