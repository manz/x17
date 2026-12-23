"""Two-hundred-and-ninety-sixth round: 00c5d899 02142000 ..'s p4 test, 18c5daf7 c00e0000 ..'s constants, 1c000015 26c383a0's p3.

Kit 295: 00c5d899 02142000 .. sets p4 at kit 294's state (e4 0x2ED6, A12 seed) but not after 18c5daf7 c00e0000 .. (e4 0x2ED7,
s6 1, A12 1); s6 alone does not stop it.  18c5daf7 c00e0000 ..'s s6 / A12 <- 1 come from none of R6, e1,
Y[0x2ED6].  1c000015 26c383a0 cleared p3 with p4 set.  Kit 294's state and planting unless noted.  Read 276
bytes.
  w75_e4    00c5d899 02142000 .., e4 0x2ED7 (A12 seed)
  w75_a12   00c5d899 02142000 .., A12 1 (e4 0x2ED6)
  w75_y1    00c5d899 02142000 .., e4 0x2ED7, Y:0x2ED7 1
  w72_r     18c5daf7 c00e0000 .., R7 5, R10 6, R12 7
  w79_00    1c000015 26c383a0, p3 and p4 clear (p3 <- !p4 gives 1, p3 & !p4 gives 0)

    python3 -I mk296.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk285 import PP  # noqa: E402
from mk294 import PLANT, W72, W75, W79  # noqa: E402
from mk295 import planted  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    y1 = tuple((a, 1 if a == 0x2ED7 else v) for a, v in PLANT)
    files = (
        ("w75_e4", planted(W75, ("lde e4, #0x2ed7",))),
        ("w75_a12", planted(W75, ("lda A12, #1",))),
        ("w75_y1", planted(W75, ("lde e4, #0x2ed7",), plant=y1)),
        ("w72_r", planted(W72, ("rimm R7, #5", "rimm R10, #6", "rimm R12, #7"))),
        ("w79_00", planted(W79, ps=tuple(k for k in PP if k not in (3, 4)))),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out296"))
