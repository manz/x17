"""Hundred-and-ninety-ninth round: the x17 word x17 traps on at 70848017 43000140 .., 70848017 43000140 41fb4644.

x17's p there: p0..p6, p8, p10, p12..p14.  Kit 184's frames:
  lad      the ladder.  20 bytes.
  full     the 69-slot readout.  276 bytes.
  p0       the 69-slot readout, p all 0.  276 bytes.
  far      the 69-slot readout, e3 0x5000 / e4 0x1234.  276 bytes.

    python3 -I mk199.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk180  # noqa: E402
from mk184 import FAR, full  # noqa: E402

WORD = [0x70848017, 0x43000140, 0x41FB4644]
PROG_P = (1, 2, 3, 4, 5, 6, 8, 10, 12, 13, 14)


def main(out):
    os.makedirs(out, exist_ok=True)
    mk180.WORD = WORD  # mk180.lad reads its module's WORD
    files = (
        ("lad", mk180.lad(0, PROG_P), 20),
        ("full", full(WORD, 0, PROG_P), 276),
        ("p0", full(WORD, 0, ()), 276),
        ("far", full(WORD, 0, PROG_P, FAR), 276),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, n) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one %d\n" % (i, name, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out199"))
