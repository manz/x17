"""Five-hundred-and-first round: AAC 0x1377 and the bundles before it.

After 1642 (0x1369, a long END) x17 runs 0x136C, 0x136F, 0x1373 in its shadow and stops at
0x1377, which may be the jump that cancels the stop (as 0x1487 did).  Kit 463's A / B frames, p all 0 / 1, then kit 476's
s9 <- e1 copy:
  136c / 136f / 1373 / 1377 _<f>_<p>: the word alone.
Read 292 bytes.  Wipe first.

    python3 -I mk501.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402

WORDS = [
    (0x136C, [0x06A00016, 0x00040004, 0x8A000105]),
    (0x136F, [0x02C00058, 0x00046562, 0x00670005, 0xE2023000]),
    (0x1373, [0x00E00018, 0x08428066, 0x0002A451, 0x02060000]),
    (0x1377, [0x06A00016, 0x00B40034, 0x8BFFF105]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, f, p), w, f == "B", p) for q, w in WORDS for f in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, b, p) in enumerate(rows, 1):
            K.write(out, name, mk463.kit(w + [K.NOP] + mk476.E1S9, b, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out501"))
