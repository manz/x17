"""Two-hundred-and-eighty-fifth round: where does 005001c3 00480008 .. land with the program's p and state?

Silicon runs 18c5daf7 c00e0000 .. (e4 <- 0x2ED7) before 0d0999cb on both passes, never 42e40227; in kits 005001c3 00480008 .. always
landed at +0x12 (0d0999cb) with p prog (1, 2, 3, 4, 6, 8, 10, 12 .. 14).  The program has p 3, 5, 6,
8, 10, 12 .. 14 there (p1, p2, p4 clear, p5 set).  A landing at +9 (18c5daf7 c00e0000 ..) would run marker R2
(offset 9) and skip R1 only.  Kit 275's lay (Y:0x2EC4 0, e1 0x2EC4), kit 216's frame, OUT 0x140.
Read 276 bytes.
  lay_pp      p as the program's
  lay_p5      p prog plus p5
  lay_no12    p prog without p1 and p2
  lay_st      p as the program's, and x17's state at 005001c3 00480008 ..: e2 0x2A70, e3 0x1F, e4 0x13C8,
              e5 0xFFFF, e6 0x31, e7 0x60, e8 9, e9 0x3FD, R1 0x880, R7 1, R10 1, R12 1

    python3 -I mk285.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk212 import PROG_P  # noqa: E402
from mk284 import LAY, planted  # noqa: E402

PP = (3, 5, 6, 8, 10, 12, 13, 14)
E1 = ("lde e1, #0x2ec4",)
ST = E1 + ("lde e2, #0x2a70", "lde e3, #0x1f", "lde e4, #0x13c8", "lde e5, #-1", "lde e6, #0x31",
           "lde e7, #0x60", "lde e8, #9", "lde e9, #0x3fd", "rimm R1, #0x880", "rimm R7, #1",
           "rimm R10, #1", "rimm R12, #1")


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("lay_pp", planted(0, LAY, PP, E1)),
        ("lay_p5", planted(0, LAY, tuple(sorted(set(PROG_P) | {5})), E1)),
        ("lay_no12", planted(0, LAY, tuple(k for k in PROG_P if k not in (1, 2)), E1)),
        ("lay_st", planted(0, LAY, PP, ST)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out285"))
