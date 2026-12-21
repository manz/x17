"""Four-hundred-and-fifty-eighth round: AAC 0x1C84's x19 (06600019 08088d00 00028218 62118000).

The route stops here: x17 has no form for it.  Kit 445's shape: the word alone, census.py's _a
frame, gen.py (A) and shifted (B) seeds, p all 0 (0) and all 1 (1).  QQQQ_S_P.  Read 292 bytes.
Wipe first.

    python3 -I mk458.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk411  # noqa: E402

C84 = [0x06600019, 0x08088D00, 0x00028218, 0x62118000]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("1c84_%s_%d" % (s, p), mk411.kit(C84, s == "B", p)) for s in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out458"))
