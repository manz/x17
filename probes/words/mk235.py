"""Two-hundred-and-thirty-fifth round: e14's writer (026003f7 4283ca00 .. or 00000019 00040000 ..) and 1142a817 b20ce19c ..'s two faces.

Kit 234: e14 <- 2 between the 40054e0f a25e0961 and 00000019 00040000 .. cuts.  Kit 233 made 1142a817 b20ce19c .. e12 <- e14 + 1 in
sequence, but alone (p5 clear: p prog) it took e12 + 1 with e14 at its seed; 00000019 00040000 .. sets p5.
cut_* use kit 228's frame and copy e14 into e1 (402003c7) at the end; the single-word files use
kit 216's frame shape with p as listed, e14 0x55, e12 0x123, then e1 <- e14.  Read 276 bytes.
  cut_1770       84a00013 23ac6102 .. 026003f7 4283ca00 ..
  w1773_r3       00000019 00040000 .. alone, R3 5, p prog
  w1770_e14      026003f7 4283ca00 .. alone, p prog
  w1777_p5off    1142a817 b20ce19c .. alone, p prog (p5 clear)
  w1777_p5on     1142a817 b20ce19c .. alone, p prog + p5

    python3 -I mk235.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk212 import PROG_P, W026003F74283CA00  # noqa: E402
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
        ("cut_1770", frame228(SEQ + W026003F74283CA00 + [K.NOP, E1_E14])),
        ("w0000001900040000_r3", frame216(W["w0000001900040000"] + [K.NOP, E1_E14], over=OVER + ("rimm R3, #5",))),
        ("w026003f74283ca00_e14", frame216(W026003F74283CA00 + [K.NOP, E1_E14], over=OVER)),
        ("w1142a817b20ce19c_p5off", frame216(W["w1142a817b20ce19c"] + [K.NOP, E1_E14], over=OVER)),
        ("w1142a817b20ce19c_p5on", frame216(W["w1142a817b20ce19c"] + [K.NOP, E1_E14], ps=p5, over=OVER)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out235"))
