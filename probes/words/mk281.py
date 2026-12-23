"""Two-hundred-and-eighty-first round: 0007f800 36400000 ..'s R3 source and its hang.

Kit 280: 0xA06 writes R3 <- 0x1010 (e1's seed) and A1 <- 0xFF; with all p set it never comes
back.  Kit 216's frame.  Read 276 bytes.
  a06_e1                p prog, e1 0x77 (R3 <- e1?)
  a06_e1b               p prog, e1 0x77, e2 0x66 (not e2)
  a06_p5 a06_p7 a06_p9 a06_p11 a06_p15
                        p prog plus that p (prog has p5, p7, p9, p11, p15 clear)

    python3 -I mk281.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk212 import PROG_P  # noqa: E402
from mk216 import frame  # noqa: E402
from mk280 import W0007F80036400000  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("0007f80036400000_e1", frame(W0007F80036400000, over=("lde e1, #0x77",))),
             ("0007f80036400000_e1b", frame(W0007F80036400000, over=("lde e1, #0x77", "lde e2, #0x66")))]
    for k in (5, 7, 9, 11, 15):
        files.append(("0007f80036400000_p%d" % k, frame(W0007F80036400000, ps=tuple(sorted(set(PROG_P) | {k})))))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out281"))
