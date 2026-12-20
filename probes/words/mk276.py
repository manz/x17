"""Two-hundred-and-seventy-sixth round: 0xB7B / 0xB7C (e4's extra step before 0x58A?).

Kit 275: 0xB69 is e1 <- Y[e1] and its jump; 0xB6F / 0xB70 leave e4 0x2ED6.  Silicon reaches
0x58A (arrival 2) with e4 0x2ED7, s6 1.  Between them x17 runs 0xB7B (0d0999cb, plog p3, p8, p3)
and 0xB7C (4c7f41cb, a jump to 0x58A, slots 0xB7D / 0xB7E nops).  Kit 216's frame, p prog.
Read 276 bytes.
  b7b       0xB7B alone; e4 0x2ED6, R6 1, s6 0x25
  b7b_p     0xB7B; p3 1, p8 0 (the others as p prog)
  b7c       0xB7C alone; e4 0x2ED6 (its markers show the jump)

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

B7B = [0x0D0999CB]
B7C = [0x4C7F41CB]
ST = ("lde e4, #0x2ed6", "rimm R6, #1", "ldi s6, #0x25")


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("b7b", frame(B7B, over=ST)),
        ("b7b_p", frame(B7B, ps=tuple(k for k in PROG_P if k != 8) if 3 in PROG_P else PROG_P, over=ST)),
        ("b7c", frame(B7C, over=ST)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out276"))
