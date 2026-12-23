"""Hundred-and-thirty-fourth round: the s1 write of x17 00200017 50010003 a0000044.

410-413 read it as: Y:[e<S1[18:15]> = e2] <- s<S1[27:24]> = s0; R<S2[8:5]> = R2 and e<{S2[0],
S1[31:29]}> = e2 <- #h[20:5] = 0; with S1[28], s<h[24:21]> = s1 <- mux S2[3:1] = 2, the Y word at
e2.  In a longer program R2 / e2 <- 0 matched and s1 came out 5 where x17 has Y:[0x129E] = 0.
Here e2 = 0x300; Y:[0x300] = 0x111, Y:[0] = 0x222 (through e1); s7 = 0x10, e4 = 0x10, A8 = 0x10;
the word; slots 0 / 1 = s1, e2.  Read 8 bytes.
s1 0x111: the Y word through the old e2; c1000034 3200016a: through the new e2 (0); 5: a constant; else an ALU.
  one

    python3 -I mk134.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORD = [0x00200017, 0x50010003, 0xA0000044]


def copy_e(k, d):
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def kit():
    w = K.seeds() + K.asm(*K.p_all(0), "ldi s9, #0x111") + K.store(9, 0x300) + [K.NOP]
    w += K.asm("ldi s9, #0x222") + K.store(9, 0) + [K.NOP]
    w += K.asm("lde e2, #0x300", "ldi s7, #0x10", "lde e4, #0x10", "lda A8, #0x10", "ldi s1, #0x777") + [K.NOP, K.NOP]
    w += WORD + [K.NOP, K.NOP, K.NOP]
    return w + copy_e(2, 12) + K.out_s(12, 1) + K.out_s(1, 0)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        K.write(out, "one", kit())
        f.write("1 one one 8\n")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out134"))
