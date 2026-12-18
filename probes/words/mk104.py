"""Hundred-and-fourth round: what does x16ld head 7, op 5 write?

Fact 431: b8631cf6 0075d905 0c0000b8 wrote s9 <- 6, read as #S2[27:25].  With S2 = 120000b8
(S2[27:25] = 1) and s9 = 8 a longer program got s9 <- 0, not 1.  a = s<S2[28:25]> (s6 / s9 here);
candidates: a >> 8 (seed s6 = 0x623 gives 6 too), #S2[27:25], or something else.  Each file:
seeds, p all 0, s6 = A6, s9 = A9, A11 = 0x100 (the word also loads X:[A11]); the word; slot 0 =
s9, slot 1 = s3 (its X load, 8 bytes).
  w12_8, w12_623, w12_1234, w12_abcdef   S2 = 120000b8, s9 = the value (s6 = 0x623)
  w0c_623, w0c_1234, w0c_abcdef          S2 = 0c0000b8 (431's), s6 = the value (s9 = 0x923)

    python3 -I mk104.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

HEAD, S1 = 0xB8631CF6, 0x0075D905
CASES = [("w12_%x" % v, 0x120000B8, 0x623, v) for v in (0x8, 0x623, 0x1234, 0xABCDEF)]
CASES += [("w0c_%x" % v, 0x0C0000B8, v, 0x923) for v in (0x623, 0x1234, 0xABCDEF)]


def kit(s2, s6, s9):
    w = K.seeds() + K.asm(*K.p_all(0)) + K.asm(*K.load24(6, s6)) + K.asm(*K.load24(9, s9))
    w += K.asm("lda A11, #0x100") + [K.NOP, K.NOP, HEAD, S1, s2, K.NOP, K.NOP, K.NOP]
    return w + K.out_s(9, 0) + K.out_s(3, 1)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, s2, s6, s9) in enumerate(CASES, 1):
            K.write(out, name, kit(s2, s6, s9))
            f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out104"))
