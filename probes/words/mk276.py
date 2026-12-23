"""Two-hundred-and-seventy-sixth round: 0d0999cb / 4c7f41cb (e4's extra step before 4405dae6?).

Kit 275: 005001c3 00480008 .. is e1 <- Y[e1] and its jump; 5005dac6 / 4180028a leave e4 0x2ED6.  Silicon reaches
4405dae6 (arrival 2) with e4 0x2ED7, s6 1.  Between them x17 runs 0d0999cb (0d0999cb, plog p3, p8, p3)
and 4c7f41cb (4c7f41cb, a jump to 4405dae6, slots 40000005 / 40000005 nops; not kitted: it would
jump 0a0001d0 80a20017 back, out of a frame).  Kit 216's frame, p prog.
Read 276 bytes.
  b7b       0d0999cb alone; e4 0x2ED6, R6 1, s6 0x25
  b7b_p     0d0999cb; p3 1, p8 0 (the others as p prog)

    python3 -I mk276.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk212 import PROG_P  # noqa: E402
from mk216 import frame  # noqa: E402

W0D0999CB = [0x0D0999CB]
ST = ("lde e4, #0x2ed6", "rimm R6, #1", "ldi s6, #0x25")


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("0d0999cb", frame(W0D0999CB, over=ST)),
        ("0d0999cb_p", frame(W0D0999CB, ps=tuple(k for k in PROG_P if k != 8), over=ST)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out276"))
