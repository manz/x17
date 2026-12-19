"""Hundred-and-fifty-second round: the store of ste a025d8cf 202b80c4.

ste (0x0F, class-001 second) with w1[16:15] = 11: e<{w1[0], h[31:29]}> = e5 <- #h[20:5] = 0x2EC7;
1369's mux 2: s1 <- e<w1[8:5]> = e6; the wr store Y:[e<w1[20:17]> = e5] <- s<w1[25:21]> = s1.  1363
had the store read e before the e write; in a longer program this word left Y:[0x2EC7] (the new
e5) = 0x480.  Here s1 = 0x123, e5 = 0x300, e6 = 0x600; the word; slots 0 / 1 = s1, e5, then
host-peek Y:[0x300] and Y:[0x2EC7] (0x2203DE1C).  Read 8 bytes.
  one

    python3 -I mk152.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402


def copy_e(k, d):
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def kit():
    w = K.seeds() + K.asm(*K.p_all(0), "ldi s1, #0x123", "lde e5, #0x300", "lde e6, #0x600") + [K.NOP, K.NOP]
    w += [0xA025D8CF, 0x202B80C4, K.NOP, K.NOP, K.NOP]
    return w + copy_e(5, 12) + K.out_s(12, 1) + K.out_s(1, 0)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        K.write(out, "one", kit())
        f.write("1 one one 8\n")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out152"))
