"""Five-hundred-and-fifty-sixth round: AAC 0x808 (00600016 00b78008 81ffef00), packet 3's first unknown word.

Kit 463's frames and dump, the word alone, then with kit 476's s9 <- e1 copy (_e):
  A_0, A_1, B_0, B_1: seeds A / B, p all 0 / 1.
  z_<x>: frame A with the s, e, R or A registers all 0 (kit 544's zero), p all 0.
Read 292 bytes.  Wipe first.

    python3 -I mk556.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402
import mk544  # noqa: E402

WORD = [0x00600016, 0x00B78008, 0x81FFEF00]


def rows():
    out = []
    for f in "AB":
        for p in (0, 1):
            out += [("%s_%d%s" % (f, p, n), mk463.kit(WORD + tail, f == "B", p)) for n, tail in (("", []), ("_e", [K.NOP] + mk476.E1S9))]
    return out + [("z_" + c, mk463.kit(mk544.zero(c) + [K.NOP] * 2 + WORD, False, 0)) for c in "seRA"]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out556"))
