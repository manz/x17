"""Two-hundred-and-sixty-fifth round: does 0xB27 repeat or loop what follows it?

0xB27 is reached in packet 0, 0xB2D never (a stub there with N 0x7000 stayed silent).  0xB27's w1
00000108 is 0xB0E's 00340108 with f15 = 0 (a jump to itself, as 0xB1B's), or it arms a repeat of
the next bundles as 0x1777 does: either way 0xB2D and 0xB30 would be slots / a body, where a
stub cannot run.  Kit 216's frame, p prog: 0xB27, then the fifteen R markers (R1, R2 first).
Read 276 bytes.
  rep_e14_2     e14 2
  rep_e14_5     e14 5
  rep_e8_2      e8 2, e14 0
  rep_e5_2      e5 2, e14 0
  rep_prog      x17's state at 0xB27: e8 0x3FF, e14 0xFFFF, e5 0x31, e1 0x2A70, A12 0x480
R1 / R2 > 1: a repeat (count in the file's register); e1 > +1: 0xB27 itself looped.

    python3 -I mk265.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402
from mk251 import B27  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("rep_e14_2", frame(B27, over=("lde e14, #2",))),
        ("rep_e14_5", frame(B27, over=("lde e14, #5",))),
        ("rep_e8_2", frame(B27, over=("lde e8, #2", "lde e14, #0"))),
        ("rep_e5_2", frame(B27, over=("lde e5, #2", "lde e14, #0"))),
        ("rep_prog", frame(B27, over=("lde e8, #0x3ff", "lde e14, #-1", "lde e5, #0x31", "lde e1, #0x2a70",
                                      "lda A12, #0x480"))),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out265"))
