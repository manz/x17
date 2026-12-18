"""Ninety-eighth round: does 1018's x17sty row also write an e?

800001d7 a8008800 62001a0a (x17sty, S2[3:1] = 5, S1[27] = 1, op 0xE at n = 0: R<S1[14:11]> = R1
<- s<S2[28:25]> = s1, Y:[e<S1[18:15]>] <- s5; fact 1018).  Silicon also changed e1 (to the 0 that
s1 held).  Candidates: e<2 * S1[2:0] + h[31]> = e1 <- s1 (the copy), or 658's AGU10 fn 0 of
x = e<S1[18:15]> = e1 (no change).  Each file: seeds, p all 0, s1 = V, s5 = 0x523, e1 = 0x7A0;
the word; slots 0..2 = e1, R1, e2 (12 bytes).
  s1_123, s1_0

    python3 -I mk98.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W = [0x800001D7, 0xA8008800, 0x62001A0A]


def copy_e(k, d):
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def kit(s1):
    w = K.seeds() + K.asm(*K.p_all(0)) + K.asm("ldi s1, #%#x" % s1, "ldi s5, #0x523", "lde e1, #0x7a0") + [K.NOP, K.NOP]
    w += W + [K.NOP, K.NOP, K.NOP] + copy_e(1, 4) + copy_e(2, 6) + [K.NOP]
    return w + K.out_s(4, 0) + K.out_r(1, 1) + K.out_s(6, 2)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, v in enumerate((0x123, 0), 1):
            K.write(out, "s1_%x" % v, kit(v))
            f.write("%d s1_%x one 12\n" % (i, v))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out98"))
