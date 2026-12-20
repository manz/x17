"""Two-hundred-and-thirty-fifth round: e14's writer (0x1770 or 0x1773) and 0x1777's two faces.

Kit 234: e14 <- 2 between the 0x176E and 0x1773 cuts.  Kit 233 made 0x1777 e12 <- e14 + 1 in
sequence, but alone (p5 clear: p prog) it took e12 + 1 with e14 at its seed; 0x1773 sets p5.
cut_* use kit 228's frame and copy e14 into e1 (402003c7) at the end; the single-word files use
kit 216's frame shape with p as listed, e14 0x55, e12 0x123, then e1 <- e14.  Read 276 bytes.
  cut_1770       0x1765 .. 0x1770
  w1773_r3       0x1773 alone, R3 5, p prog
  w1770_e14      0x1770 alone, p prog
  w1777_p5off    0x1777 alone, p prog (p5 clear)
  w1777_p5on     0x1777 alone, p prog + p5

    python3 -I mk235.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk212 import PROG_P, W1770  # noqa: E402
from mk215 import WORDS  # noqa: E402
from mk216 import frame as frame216  # noqa: E402
from mk220 import SEQ  # noqa: E402
from mk228 import frame as frame228  # noqa: E402
from mk234 import E1_E14  # noqa: E402

W = dict(WORDS)
OVER = ("lde e14, #0x55", "lde e12, #0x123")


def main(out):
    os.makedirs(out, exist_ok=True)
    p5 = tuple(sorted(PROG_P + (5,)))
    files = (
        ("cut_1770", frame228(SEQ + W1770 + [K.NOP, E1_E14])),
        ("w1773_r3", frame216(W["w1773"] + [K.NOP, E1_E14], over=OVER + ("rimm R3, #5",))),
        ("w1770_e14", frame216(W1770 + [K.NOP, E1_E14], over=OVER)),
        ("w1777_p5off", frame216(W["w1777"] + [K.NOP, E1_E14], over=OVER)),
        ("w1777_p5on", frame216(W["w1777"] + [K.NOP, E1_E14], ps=p5, over=OVER)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out235"))
