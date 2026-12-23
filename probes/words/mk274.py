"""Two-hundred-and-seventy-fourth round: 9c05d895 660003c0's p3 flip: !p3 or !p4?

Kit 272: 9c05d895 660003c0 9c05d895 660003c0 writes e1 <- 0x2EC4 and p3 <- !p3, or !p4 (p3 = p4 going in
every file).  In the program p3 1 and p4 0 there.  Kit 216's frame.  Read 276 bytes.
  p3_only   p3 set, p4 clear (the program's case)
  p4_only   p4 set, p3 clear

    python3 -I mk274.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402
from mk272 import W9C05D895660003C0  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (("p3_only", frame(W9C05D895660003C0, ps=(3,))), ("p4_only", frame(W9C05D895660003C0, ps=(4,))))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out274"))
