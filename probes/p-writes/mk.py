"""Three writes the sweep caught that x17 lacks or gets wrong, one file each.

and:  x18.and s1, s1, s12 (class 011, cond code 0x1D, p<w2[17:14]> = p1, b = s12).  x17 writes
      p1 <- (v == 0); the sweep read p1 = 1 with v != 0.  p1 preset 0 / 1 times v zero / nonzero.
alu:  x19.alu s12, s14, s10, #0x17.  The sweep read p15 0 -> 1 four times; x17 writes no p.
      p15 preset 0 / 1 times six operand pairs.
norm: x01.norm s3, s15.  The sweep read A5 0x250 -> 0x252; x17 leaves A5.  A5 after one, two and
      three in a row, from the seed and from 0x7FFE.
Results: and/alu (s dest, p) a case, slots 2i, 2i + 1; norm A5 then s3 a case.

    python3 -I mk.py [OUTDIR]
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import kitlib as K  # noqa: E402

AND = [0x3A000018, 0x000181C0, 0x00004004, 0x61D53805]
ALU = [0x000006F9, 0x0C6A5808, 0x003BC101, 0x81E18008]
NORM = [0x28001381, 0x00000580, 0x280000FC, 0x000280A0, 0x00040002, 0x28200900, 0x00300030]

AND_CASES = [(p, a, b) for p in (0, 1) for a, b in ((0x123, 0xC23), (0x100, 0x023), (0, 0xC23), (-1, 0x800000))]
ALU_CASES = [(p, a, b) for p in (0, 1) for a, b in ((0xE23, 0xA23), (0xA23, 0xE23), (5, 5), (-3, 7), (0x7FFFFF, -1), (0, 0))]


def pset(k, v):
    return K.asm("%s p%d" % ("x18.pset" if v else "x18.pclr", k))


def and_kit():
    w = K.seeds()
    for i, (p, a, b) in enumerate(AND_CASES):
        w += K.asm(*K.load24(1, a), *K.load24(12, b)) + pset(1, p) + [K.NOP, K.NOP] + AND + [K.NOP, K.NOP]
        w += K.out_s(1, 2 * i) + K.out_p(1, 2 * i + 1)
    return w


def alu_kit():
    w = K.seeds()
    for i, (p, a, b) in enumerate(ALU_CASES):
        w += K.asm(*K.load24(14, a), *K.load24(10, b)) + pset(15, p) + [K.NOP, K.NOP] + ALU + [K.NOP, K.NOP]
        w += K.out_s(12, 2 * i) + K.out_p(15, 2 * i + 1)
    return w


def norm_kit():
    w = K.seeds()
    i = 0
    for start in (None, 0x7FFE):
        for n in (1, 2, 3):
            if start is not None:
                w += K.asm("lda A5, #%#x" % start)
            else:
                w += K.asm("lda A5, #0x250")
            w += [K.NOP, K.NOP] + (NORM + [K.NOP]) * n + [K.NOP]
            w += K.out_a(5, 2 * i) + K.out_s(3, 2 * i + 1)
            i += 1
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    K.write(out, "and", and_kit())
    K.write(out, "alu", alu_kit())
    K.write(out, "norm", norm_kit())


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "out"))
