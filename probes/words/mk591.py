"""Five-hundred-and-ninety-first round: which p the route words test, and what sets theirs.

Kit 587 has 0000f800 01800018 .. not jump with p clear: its old rule was read under the program's p alone.
  j<qqqq>_<b>: kit 587's words, frame A, p<k> = bit b of k: the four rows spell the p.
  n<qqqq>_<v>: every e = v, for the words that change a p there.
Kit 463's dump.  Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk591.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk586  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk574 import DELAY  # noqa: E402
from mk581 import bits, every_e  # noqa: E402
from mk587 import WORDS  # noqa: E402

DONE = {q for q, w in mk586.WORDS if len(w) > 2}
SETS = ("1de0001700000a90", "c08691d600a04504", "0e000010a4f7e5ee", "0c054e1718069200", "0000000300300120", "190281e300180118", "990281e3a0000119", "4c054e17c037281e", "a2000010be07636d", "aaa", "2bc0001222080020", "d0000457f9938303", "d00000d768128303", "000000184940005001")


def rows():
    on = ENABLE + DELAY
    out = [("j%s_%d" % (q, b), on + mk463.kit(bits(b) + w, False, 0)) for q, w in WORDS if q not in DONE for b in range(4)]
    return out + [("n%s_%d" % (q, v), on + mk463.kit(every_e(v) + w, False, 0)) for q, w in WORDS if q in SETS for v in (0, 1, 2)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out591"))
