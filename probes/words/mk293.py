"""Two-hundred-and-ninety-third round: which p does 9c05d895 660003c0's p3 write read?

Kit 292: 9c05d895 660003c0 9c05d895 660003c0 gives p3 0 with the program's p (3, 5, 6, 8, 10, 12 .. 14)
and 1 with p3 alone; kits 272 / 274 fit p3 <- !(p3 & pX) with pX among p6, p8, p10, p12 .. p14
(p4 was set together with them every time).  Kit 216's frame.  Read 276 bytes.
  p3_pK       p3 and pK set (K = 6, 8, 10, 12, 13, 14), others clear
  pall_no3    the program's p without p3 (!pX alone, or !(p3 & pX)?)

    python3 -I mk293.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402
from mk285 import PP  # noqa: E402
from mk290 import W9C05D895660003C0  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("p3_p%d" % k, frame(W9C05D895660003C0, ps=(3, k))) for k in (6, 8, 10, 12, 13, 14)]
    files.append(("pall_no3", frame(W9C05D895660003C0, ps=tuple(k for k in PP if k != 3))))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out293"))
