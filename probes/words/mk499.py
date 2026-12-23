"""Four-hundred-and-ninety-ninth round: the sources of 00000036 16664000 ..'s s6 and 06c00056 00856000 ..'s e8.

Kit 498: 00000036 16664000 .. writes s5 <- e8 and s6 <- 0x2D180 (A) / 0x16880 (B), from no plant alone;
06c00056 00856000 .. writes s6 <- 2 and e8 <- 6 / 3, s6's old bits [23:8] in both frames.  Kit 463's A frame,
p all 0, one register set again just before the word, then kit 476's s9 <- e1 copy:
  1363_a6_<v> / 1363_e8_<v> / 1363_s6_<v> / 1363_s5_<v> / 1366_s6_<v>.
Read 292 bytes.  Wipe first.

    python3 -I mk499.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402

W0000003616664000 = [0x00000036, 0x16664000, 0x6A00202C]
W06C0005600856000 = [0x06C00056, 0x00856000, 0xEC350085]


def rows():
    for v in (0x0, 0x1, 0x100, 0x400):
        yield "0000003616664000_a6_%x" % v, K.asm("lda A6, #%#x" % v), W0000003616664000
    for v in (0x0, 0x1, 0x100, 0x7FFF):
        yield "0000003616664000_e8_%x" % v, K.asm("lde e8, #%#x" % v), W0000003616664000
    for v in (0x0, 0x1, 0x10000, 0x7FFFFF):
        yield "0000003616664000_s6_%x" % v, K.asm(*K.load24(6, v)), W0000003616664000
    for v in (0x0, 0x10000):
        yield "0000003616664000_s5_%x" % v, K.asm(*K.load24(5, v)), W0000003616664000
    for v in (0x0, 0x1234, 0x7F0000, 0xFFFF00):
        yield "06c0005600856000_s6_%x" % v, K.asm(*K.load24(6, v)), W06C0005600856000


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, pre, w) in enumerate(rows(), 1):
            K.write(out, name, mk463.kit(pre + w + [K.NOP] + mk476.E1S9, False, 0))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out499"))
