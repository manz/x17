"""Three-hundred-and-eighth round: 0x4B7's 6040d9eb predicate, one p at a time.

Kit 307: 0xB7F's 618000eb jumps when p8 is clear.  6040d9eb (0x4B7) is the same form with other
high bits ([31:21] 0x302 against 0x30C), so its p may differ.  p all clear except one, 6040d9eb
in kit 216's frame; +0x6CF leaves the frame, so a timeout = taken.  Read 276 bytes.
  only_pK   K = 2, 3, 4, 8, 10, 12, 13, 14

    python3 -I mk308.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402
from mk306 import W4B7  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("only_p%d" % k, frame(W4B7, ps=(k,))) for k in (2, 3, 4, 8, 10, 12, 13, 14)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out308"))
