"""Two-hundred-and-sixty-fourth round: 1d0330e3 00000018 ..'s select threshold T (9 .. 0x10).

Kit 263: s6 <- s7 for signed s6 -1, 0 .. 8; 0 for 0x10, 0x1F.  Kit 263's files for s6 = 9, 0xA,
0xB, 0xC, 0xD, 0xE, 0xF.  Read 276 bytes.

    python3 -I mk264.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import mk263  # noqa: E402

if __name__ == "__main__":
    mk263.VALUES = tuple(range(9, 0x10))
    mk263.main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out264"))
