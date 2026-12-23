"""Five-hundred-and-fifth round: what 00e5db19 01442000 ..'s p7 tests.

Kit 504: 00e5db19 01442000 .. alone writes s7 <- R6, e4 <- 0x2ED8, p7 <- 1 (frames A / B, p all 0 / 1); on the
route silicon leaves p7 0 with R6 = 1, e4 = 0, s7 = 0 coming in (ck104).  Kit 463's A frame, p all
0, one register set again before the word, kit 476's s9 <- e1 copy:
  r6_<v> / e4_<v> / s7_<v>, and route: R6 1, e4 0, s7 0 together.
Read 292 bytes.  Wipe first.

    python3 -I mk505.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402

W00E5DB1901442000 = [0x00E5DB19, 0x01442000, 0x3B000000, 0x01D5B001]


def rows():
    for v in (0x0, 0x1, 0x2, 0x8000, 0xFFFF):
        yield "r6_%x" % v, K.asm("rimm R6, #%#x" % v)
    for v in (0x0, 0xFFFF):
        yield "e4_%x" % v, K.asm("lde e4, #%#x" % v)
    for v in (0x0, 0x1):
        yield "s7_%x" % v, K.asm(*K.load24(7, v))
    yield "route", K.asm("rimm R6, #0x1", "lde e4, #0x0", "ldi s7, #0")


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, pre) in enumerate(rows(), 1):
            K.write(out, name, mk463.kit(pre + W00E5DB1901442000 + [K.NOP] + mk476.E1S9, False, 0))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out505"))
