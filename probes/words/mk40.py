"""Fortieth round: a counted repeat, a delay-slot word and a wide x02's landing.

28200017 60012d50 61fcb804 in a decoder on silicon (s1 = 0x480, s3 = 0, R5 = 0, R6 = 4,
R8 = 0x144E, R10 = 2, p7/p10/p12/p13 set) left s1 = 0xC80, s3 = 2, R5 = 0xC00, R10 = 0, p10 = 0:
a repeat counted by R10.  Every s/e/A/R zeroed, then those values, R10 = N; the word, two nops,
the sweep dump (312 bytes).
  w381_r10_1, w381_r10_2, w381_r10_3
w25f_sJ  3e9fb2d6 17040004 96000144 (runs as a delay slot in an ALAC decoder): mk11's regs files.
w259     00000002 00022040 0000006c 20000000 10000858 70021085 (a 6-word x02 a decoder jumps from):
         the word, its delay slots as two nops, then 0x80 one-syllable `alu s10, s10, s13, #14`
         and slot 0 = s10 (0x80 = fell through).  4 bytes.

    python3 -I mk40.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk39", os.path.join(HERE, "mk39.py"))
M39 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M39)
M11, SW, FL = M39.M11, M39.SW, M39.FL

W25F = [0x3E9FB2D6, 0x17040004, 0x96000144]
W259 = [0x00000002, 0x00022040, 0x0000006C, 0x20000000, 0x10000858, 0x70021085]


def r10_file(n, index):
    regs = {"s": {1: 0x480}, "R": {6: 4, 8: 0x144E, 10: n}}
    return M39.dec_file(regs, index)


def sled():
    w = K.seeds() + K.asm("ldi s13, #1", "ldi s10, #0") + K.asm(*K.p_all(0)) + [K.NOP, K.NOP]
    w += W259 + [K.NOP, K.NOP] + K.asm(*["alu s10, s10, s13, #14"] * 0x80)
    return K.program(w + [K.NOP, K.NOP] + K.out_s(10, 0))


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for n in (1, 2, 3):
            i += 1
            K.write(out, "w381_r10_%d" % n, r10_file(n, i))
            f.write("%d w381_r10_%d one 312\n" % (i, n))
        for j in (0, 1):
            i += 1
            K.write(out, "w25f_s%d" % j, M11.regs(W25F, j, 0, i))
            f.write("%d w25f_s%d one 312\n" % (i, j))
        i += 1
        with open(os.path.join(out, "w259.bin"), "wb") as g:
            g.write(sled())
        f.write("%d w259 one 4\n" % i)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out40"))
