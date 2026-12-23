"""Three-hundred-and-twenty-ninth round: the p8 and p3 writers of a run of words.

Silicon, packet 0, first arrivals: p3 / p8 = 1 / 0 at 0005d913 38a00b00 and 0 / 1 at 9c029c95 30004219, and 0c01b808
(br on p3) is taken; x17 has p8 0 at 9c029c95 30004219 and p3 0 at 0c01b808.  Words x17 runs generically
there: 18000019 00045000 .. 18000019 .., 00001802 00000000 .. 00001802 .., 00a729c0 00000018 .. 00a729c0 .., 00000003 00000000 .. 00000003 .. and
9c029c95 30004219 9c029c95 30004219.
  w_Q_P     word Q alone, p1 .. p15 all P (0 or 1) first.
  c08_A_B   9c029c95 30004219 alone, p all A, then p8 <- B.
Out p3, p8, p7, p12 (slots 0 .. 3).  Read 16 bytes.

    python3 -I mk329.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORDS = {
    0x1800001900045000: [0x18000019, 0x00045000, 0x00000008, 0x27A00000],
    0x0000180200000000: [0x00001802, 0x00000000, 0x06C2E000, 0x18100000, 0x0000F028, 0x00841000],
    0x00A729C000000018: [0x00A729C0, 0x00000018, 0xB380C100, 0x00C00000, 0x3C100000, 0x06000000, 0x00000000],
    0x00000003000000000798E000: [0x00000003, 0x00000000, 0x0798E000, 0x1860000C, 0x0002C000, 0x00200120],
    0x9C029C9530004219: [0x9C029C95, 0x30004219],
}


def kit(q, p, p8=None):
    w = K.seeds() + K.asm(*K.p_all(p))
    if p8 is not None:
        w += K.asm("x18.%s p8" % ("pset" if p8 else "pclr"))
    w += [K.NOP] + WORDS[q] + [K.NOP] * 3
    w += K.out_p(3, 0) + K.out_p(8, 1) + K.out_p(7, 2) + K.out_p(12, 3)
    return w + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("w_%x_%d" % (q, p), kit(q, p)) for q in WORDS for p in (0, 1)]
    files += [("c08_%d_%d" % (a, b), kit(0x9C029C9530004219, a, b)) for a in (0, 1) for b in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 16\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out329"))
