"""Five-hundred-and-fourth round: 00e5db19 01442000 3b000000 01d5b001, whose generic
decode sets p7 where silicon leaves 0 (ck104).  Kit 463's A / B frames, p all 0 / 1, then kit 476's s9 <- e1 copy:
  1325_<f>_<p>: the word alone.
Read 292 bytes.  Wipe first.

    python3 -I mk504.py [OUTDIR]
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


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("00e5db1901442000_%s_%d" % (f, p), f == "B", p) for f in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, b, p) in enumerate(rows, 1):
            K.write(out, name, mk463.kit(W00E5DB1901442000 + [K.NOP] + mk476.E1S9, b, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out504"))
