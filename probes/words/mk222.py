"""Two-hundred-and-twenty-second round: 0x1765's R1, 0xB0E's data writes, and 0xB14.

Kit 220: 0x1765 (84a00013 23ac6102) wrote R1 <- 0x10D1 in the frame (e5 0, e13 seed 0x10D0);
x17 has R1 <- 0x11F + pass in the program (e13 0x11F there).  Kit 218 / 221: 0xB0E writes e1
0x1010 -> 0x1021, e8 0x1080 -> 0x108F, s6 0x15DF or 0xDB0 by frame, p4 <- 1, and jumps on p4 to
q + 13; x17 now stops at its first slot, 0xB14's x00 (00000d40 001c0140 28010018 80800183
40000231 4f800018 00707062).  Kit 216's frame.  Read 276 bytes.
  w1765_e13     0x1765, e5 0, e13 0x11F
  w1765_e5      0x1765, e5 1, e13 0x11F
  w1765_r1      0x1765, e5 0, e13 0x11F, R1 5
  b0e_seeds2    0xB0E, p0 only, e1 0x200, e8 0x300, s6 0x400, e2 / e3 / e4 / e9 / e10 0
  b14_prog      0xB14, p as x17's there (p0, p3..p6, p8, p10, p12..p14)
  b14_p0        0xB14, p all 0

    python3 -I mk222.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402
from mk218 import P_B0E, WB0E  # noqa: E402
from mk220 import W1765  # noqa: E402

WB14 = [0x00000D40, 0x001C0140, 0x28010018, 0x80800183, 0x40000231, 0x4F800018, 0x00707062]


def main(out):
    os.makedirs(out, exist_ok=True)
    zero = tuple("lde e%d, #0" % k for k in (2, 3, 4, 9, 10))
    files = (
        ("w1765_e13", frame(W1765, over=("lde e5, #0", "lde e13, #0x11f"))),
        ("w1765_e5", frame(W1765, over=("lde e5, #1", "lde e13, #0x11f"))),
        ("w1765_r1", frame(W1765, over=("lde e5, #0", "lde e13, #0x11f", "rimm R1, #5"))),
        ("b0e_seeds2", frame(WB0E, ps=(), over=("lde e1, #0x200", "lde e8, #0x300", "ldi s6, #0x400") + zero)),
        ("b14_prog", frame(WB14, ps=P_B0E)),
        ("b14_p0", frame(WB14, ps=())),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out222"))
