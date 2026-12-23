"""Four-hundred-and-ninety-fifth round: 1c000015 2ce383b8, where x17 stops after c0000010 28b87f8d's
branch to 0005da4f ae700021.  Kit 463's A / B frames, p all 0 / 1, then kit 476's s9 <- e1 copy:
  132b_<f>_<p>: the word alone.
Read 292 bytes.  Wipe first.

    python3 -I mk495.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402

W1C0000152CE383B8 = [0x1C000015, 0x2CE383B8]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("1c0000152ce383b8_%s_%d" % (f, p), f == "B", p) for f in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, b, p) in enumerate(rows, 1):
            K.write(out, name, mk463.kit(W1C0000152CE383B8 + [K.NOP] + mk476.E1S9, b, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out495"))
