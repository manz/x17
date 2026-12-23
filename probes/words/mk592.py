"""Five-hundred-and-ninety-second round: 00004002 00000000 ..'s p1, and a run of words.

Kit 589: 00004002 00000000 .. sets p1 whatever s, e, R and A hold, so it reads Y:[e4], even in every seed.
  y_<v>: Y:[e4] = v, then 00004002 00000000 ...
  w, j, n<qqqq>: the unread words from 0xAFC on: kit 586's rows, p-coded rows, and every e = 0, 1, 2.
  jadd_<b>: 09390231 21ad7520, p<k> = bit b of k: the p that keeps s2's sign.
Kit 463's dump.  Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk592.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk574 import DELAY  # noqa: E402
from mk581 import bits, every_e  # noqa: E402
from mk587 import NOP2, W  # noqa: E402

WORDS = [
    ("afc", [0x0C0189D1, 0x21AD7900]),
    ("afe", [0x080001D7, 0x130D0400, 0x46000176]),
    ("0939823122e00720", [0x09398231, 0x22E00720]),
    ("0060001930041003", [0x00600019, 0x30041003, 0x02C60000, 0x1B600800]),
    ("2cc5db2f20000202", [0x2CC5DB2F, 0x20000202]),
    ("2cc5db2f2000020201", [0x2CC5DB2F, 0x20000202]),
    ("000021c200000008", [0x000021C2, 0x00000008, 0x00018000, 0x00000000, 0x00000868, 0xC0020024]),
    ("9c05d7f5300003e0", [0x9C05D7F5, 0x300003E0]),
    ("bbd", [0x80000019, 0x60004200, 0x0101A701, 0x89D58000]),
]


def sweep(words):
    on = ENABLE + DELAY
    out = [("w%s_%s%d" % (q, f, p), on + mk463.kit(w, f == "B", p)) for q, w in words for f in "AB" for p in (0, 1)]
    out += [("j%s_%d" % (q, b), on + mk463.kit(bits(b) + w, False, 0)) for q, w in words for b in range(4)]
    return out + [("n%s_%d" % (q, v), on + mk463.kit(every_e(v) + w, False, 0)) for q, w in words for v in (0, 1, 2)]


def rows():
    put = lambda v: K.asm("ldi s3, #%#x" % v, "lde e7, #0x1300", "lde e4, #0x1300") + NOP2 + [0xC0C006E8] + NOP2
    out = [("y_%x" % v, mk463.kit(put(v) + W["0000400200000000"], False, 0)) for v in (0, 1, 2, 3, 8, 9, 0x7FFF, 0xFFFF)]
    out += [("jadd_%d" % b, mk463.kit(bits(b) + W["add"], False, 0)) for b in range(4)]
    return out + sweep(WORDS)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out592"))
