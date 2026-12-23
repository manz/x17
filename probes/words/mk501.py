"""Five-hundred-and-first round: 06a00016 00b40034 .. and the bundles before it.

After 1642 (02e00016 02185560 .., a long END) x17 runs 06a00016 00040004 .., 02c00058 00046562 .., 00e00018 08428066 .. in its shadow and stops at
06a00016 00b40034 .., which may be the jump that cancels the stop (as 40000003 1fc80001 .. did).  Kit 463's A / B frames, p all 0 / 1, then kit 476's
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
    (0x06A0001600040004, [0x06A00016, 0x00040004, 0x8A000105]),
    (0x02C0005800046562, [0x02C00058, 0x00046562, 0x00670005, 0xE2023000]),
    (0x00E0001808428066, [0x00E00018, 0x08428066, 0x0002A451, 0x02060000]),
    (0x06A0001600B40034, [0x06A00016, 0x00B40034, 0x8BFFF105]),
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
