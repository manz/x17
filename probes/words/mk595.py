"""Five-hundred-and-ninety-fifth round: the A registers four dequantiser words add.

Kit 593: 04404014 c2000218's, 0d4298d7 00c42700 ..'s and 20402014 c2000218's A3 is R + two A registers, and 30000016 80002003 ..'s e6 is an A register >> 5;
its frames fit several.  f<qqqq>_<g>: kit 594's one-hot rows.  Read 292 bytes.  Wipe first.

    python3 -I mk595.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
from mk587 import one_hot  # noqa: E402
from mk593 import WORDS  # noqa: E402

QS = ("04404014c2000218", "3000001680002003", "0d4298d700c42700", "20402014c2000218")


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("f%s_%s" % (q, g), mk463.kit(one_hot(g) + w, False, 0)) for q, w in WORDS if q in QS for g in "seRA"]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows, 1):
            K.write(out, name, w)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out595"))
