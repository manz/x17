"""Four-hundred-and-thirty-third round: AAC 0x10D8 .. 0x10E3, the X scan loop.

With 1577 / 1578 x17 matches silicon at 0x10D8 (ck44) and then spins in 0x10DC .. 0x10E3:
0x10E1 (a bcc in 0x10DF's delay slots) writes e4 <- 0x2ED8 in x17 each pass, so 0x10DC's e4
count never ends.  Each word alone, census.py's _a frame, gen.py (A) and shifted (B) seeds,
p all 0 (0) and all 1 (1); jumps leave partial dumps.
  QQQQ_S_P
Read 292 bytes.  Wipe first.

    python3 -I mk433.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk411  # noqa: E402

WORDS = [
    (0x10D8, [0x1CA00018, 0x0013E306, 0x80000000, 0xA006002B]),
    (0x10DC, [0x3282AD57, 0x9802A076, 0xC6044D01]),
    (0x10E1, [0x5405DB10, 0xE00C5A9A]),
    (0x10E3, [0x5D1D016D]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, s, p), mk411.kit(w, s == "B", p)) for q, w in WORDS for s in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out433"))
