"""Three-hundred-and-seventh round: the 0x6..eb predicate, one p at a time.

Kits 305 / 306: 618000eb (0xB7F) jumps +7 with p all clear only; clearing p5 or p6 from the
program's p does not make it jump.  Here p all clear except one, 618000eb in kit 216's frame
(taken: R3 .. R6 skipped).  Read 276 bytes.
  only_pK   K = 3, 4, 8, 10, 12, 13, 14

    python3 -I mk307.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402
from mk306 import B7F  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("only_p%d" % k, frame(B7F, ps=(k,))) for k in (3, 4, 8, 10, 12, 13, 14)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out307"))
