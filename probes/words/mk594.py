"""Five-hundred-and-ninety-fourth round: where AAC 0x9FB and 0x1DF4 jump, and three sums' addends.

Kits 588 and 593: both words cut the readout with p all 1; 0x1ED0's A7 and 0x1ED4's A4 and A11
fit several pairs of registers.
  l<qqqq>_<p>: kit 180's ladder around the word (s12: 2 fall-through, 1 low landing, 3 high landing;
      s9 counts the steps run), p all 0, all 1, and p<k> = bit b of k.  Read 20 bytes.
  f<qqqq>_<g>: only group g seeded, register k = 1 << (k - 1), p all 0.  Read 292 bytes.
Wipe first.

    python3 -I mk594.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk180  # noqa: E402
import mk463  # noqa: E402
from mk587 import one_hot  # noqa: E402

W = {
    "9fb": [0xA1538019, 0x37C4050D, 0x00000000, 0xE0000001],
    "1df4": [0x090001C3, 0x1E040028, 0x18040000, 0x00200000, 0x00000000, 0x80004030],
    "1ed0": [0x80000018, 0xA1040001, 0x000000E5, 0x40512180],
    "1ed4": [0x94000017, 0x01042205, 0xC0200000],
}
PS = [("p0", 0, ()), ("p1", 1, ())] + [("b%d" % b, 0, [k for k in range(1, 16) if k >> b & 1]) for b in range(4)]


def ladder(w, p, ps):
    mk180.WORD = w
    return mk180.lad(p, ps)


def rows():
    out = [("l%s_%s" % (q, n), ladder(W[q], p, ps), 20) for q in ("9fb", "1df4") for n, p, ps in PS]
    return out + [("f%s_%s" % (q, g), mk463.kit(one_hot(g) + W[q], False, 0), 292) for q in ("9fb", "1ed0", "1ed4") for g in "ARe"]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, n) in enumerate(rows(), 1):
            K.write(out, name, w)
            f.write("%d %s one %d\n" % (i, name, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out594"))
