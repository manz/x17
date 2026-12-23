"""Two-hundred-and-ninety-seventh round: 00c5d899 02142000 ..'s p4 compare.

Kit 296: 00c5d899 02142000 25010016 09c63001 sets p4 with A12 0x2C0 and e1 1, not with
A12 1 and e1 1; e4 and Y[e4] do not enter.  18c5daf7 c00e0000 .. leaves A12 1 every pass, and e1 counts passes
(005001c3 00480008 ..'s Y[0x2EC4], 42e40227's + 1).  Kit 294's state and planting unless noted.  Read 276 bytes.
  a1_e0     A12 1, e1 0
  a1_e2     A12 1, e1 2
  a2_e1     A12 2, e1 1
  a2_e3     A12 2, e1 3
  a1_e8000  A12 1, e1 0x8000 (signed?)

    python3 -I mk297.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk294 import W75  # noqa: E402
from mk295 import planted  # noqa: E402

CASES = (("a1_e0", 1, 0), ("a1_e2", 1, 2), ("a2_e1", 2, 1), ("a2_e3", 2, 3), ("a1_e8000", 1, 0x8000))


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [(n, planted(W75, ("lda A12, #%d" % a, "lde e1, #0x%x" % e))) for n, a, e in CASES]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out297"))
