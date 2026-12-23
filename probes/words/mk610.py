"""Six-hundred-and-tenth round: 60b5396d's test against s6, the operand its fields name.

Kit 609 swept s7 against s5: p8 read 1 in every row, and s7 never equalled s6, so "s7 != s6" and
"always 1" both fit.
  t<i>_<P>  60b5396d with s7, s6 = PAIRS[i], p all P.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk610.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk609  # noqa: E402
from mk312 import PAT  # noqa: E402

PAIRS = [(0, 0), (5, 5), (4, 5), (6, 5), (0x800000, 0x800000), (0xFFFFFF, 0xFFFFFF), (0xFFFFFF, 1),
         (0x10005, 5), (0x7FFFFF, 0x7FFFFF), (0, 1), (1, 0)]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("t%d_%d" % (i, p), mk609.frame(mk609.WORDS[0][1], False, p, ((7, a), (6, b)))) for i, (a, b) in enumerate(PAIRS) for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows, 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out610"))
