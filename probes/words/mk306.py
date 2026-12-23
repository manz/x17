"""Three-hundred-and-sixth round: the p behind the 0x6..eb jumps.

Kit 305: 618000eb and 6040d9eb jump with p all clear, not with p all set or the
program's p (3, 5, 6, 8, 10, 12 .. 14).  x17's p at 6040d9eb: visit 1 p4, p6, p8 .. p10, p12 .. p14;
visit 2 (after packet 0's tail, where silicon seems to jump) p4, p5, p7 .. p10, p12 .. p14: p6
clear.  Kit 216's frame.  Read 276 bytes (a 6040d9eb timeout = taken).
  b7f_no6     618000eb, the program's p without p6
  b7f_no5     618000eb, the program's p without p5
  w4b7_no6    6040d9eb, the program's p without p6
  w4b7_v1     6040d9eb, x17's p at visit 1
  w4b7_v2     6040d9eb, x17's p at visit 2

    python3 -I mk306.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402
from mk285 import PP  # noqa: E402

B7F, W4B7 = [0x618000EB], [0x6040D9EB]


def without(k):
    return tuple(i for i in PP if i != k)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("618000eb_no6", frame(B7F, ps=without(6))),
        ("618000eb_no5", frame(B7F, ps=without(5))),
        ("w6040d9eb_no6", frame(W4B7, ps=without(6))),
        ("w6040d9eb_v1", frame(W4B7, ps=(4, 6, 8, 9, 10, 12, 13, 14))),
        ("w6040d9eb_v2", frame(W4B7, ps=(4, 5, 7, 8, 9, 10, 12, 13, 14))),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out306"))
