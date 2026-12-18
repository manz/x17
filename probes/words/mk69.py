"""Sixty-ninth round: an ld0e that, in a decoder, also clears s9's low bits and moves A11 on.

0x32F 9c03384e 50040595 (ld0e s0, #0x19c2, #2; code 14 m 0: s5 <- s9 + s5).  Silicon, in context:
s9 0x500F -> 0x5000 and A11 0x198D -> 0x19EE (#0x19C2 + 0x2C); x17 gives s9 unchanged, A11 0x19C2.
Sibling words at 0x315 / 0x344 match.  mk11's regs files (seeds 0 / 1, p all 0), plus files from
the decoder's state (s5 0xC3CE (ldi is 16-bit), s9 0x500F, A11 0x198D, rest mk11 seeds 0), and the same with
s9 0x5000, 312 bytes each.

    python3 -I mk69.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk11", os.path.join(HERE, "mk11.py"))
M11 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M11)
SW, FL = M11.SW, M11.FL

W32F = [0x9C03384E, 0x50040595]


def dec(s9, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(0)) + M11.prep(0)
    w += K.asm("ldi s5, #0xc3ce", "ldi s9, #%#x" % s9, "lda A11, #0x198d") + K.asm(*K.p_all(0)) + [K.NOP, K.NOP]
    return w + W32F + [K.NOP, K.NOP] + list(FL.dump())


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for j in (0, 1):
            i += 1
            K.write(out, "w32f_s%d" % j, M11.regs(W32F, j, 0, i))
            f.write("%d w32f_s%d one 312\n" % (i, j))
        for s9 in (0x500F, 0x5000):
            i += 1
            K.write(out, "w32f_dec_%x" % s9, dec(s9, i))
            f.write("%d w32f_dec_%x one 312\n" % (i, s9))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out69"))
