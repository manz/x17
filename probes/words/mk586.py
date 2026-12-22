"""Five-hundred-and-eighty-sixth round: AAC 0x830 .. 0x863 and 0x9CC .. 0xAF6 word by word.

The words packet 3 runs there that no kit has read.  x17 takes 0x841's jump to 0x18AC, silicon does
not (ck145: p1 0 at 0x863).
  w<qqqq>_<f><p>: the word alone, frame f, p all p, kit 580's row and dump.
  j<qqqq>_<b>: frame A, p<k> = bit b of k: the four rows spell the p a word tests.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk586.py [OUTDIR]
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
from mk581 import bits  # noqa: E402

WORDS = [
    ("830", [0xC0146010, 0x4084013B]),
    ("832", [0x5E00028A]),
    ("833", [0x44156810, 0x4614012A]),
    ("835", [0x98001004, 0x00000501, 0x00100000, 0x20000000, 0x0000082A, 0x32060000]),
    ("83b", [0x00004002, 0x00000000, 0x00002000, 0x20000000, 0x00008818, 0x00001000]),
    ("841", [0x0000C000, 0x41AEA000, 0x00000000, 0xA0000003, 0x10000000, 0x02000000, 0x37001002]),
    ("849", [0x409DD001, 0x0002A502, 0xE8008000, 0x00000100, 0x00000001, 0xC2000900, 0x17000000]),
    ("850", [0xA0151010, 0x40140136]),
    ("85e", [0x00041110, 0x40173000]),
    ("863", [0x18002017, 0xA0020592, 0x6025B800]),
    ("860", [0x20006017, 0x28002500, 0x00000C00]),
    ("9cb", [0x414002AA]),
    ("9cc", [0x00E5D92F, 0x20000105]),
    ("9ce", [0xA6E5D8EF, 0x32F1EC84]),
    ("9d1", [0x04156AB0, 0x4417712A]),
    ("9d3", [0x80152AAB]),
    ("a11", [0x8013A22B]),
    ("a99", [0x40002CC9]),
    ("a9a", [0x40200227]),
    ("a9e", [0x00000010, 0xA0663220]),
    ("abc", [0x98A54E13, 0x23AC7B02]),
    ("abe", [0x093A5019, 0xA4020000, 0x00000007, 0x40528000]),
    ("ac2", [0x84200019, 0x08028838, 0x00001600, 0x6E028000]),
    ("ac6", [0x9C0238B8, 0xA2750102, 0x00000400, 0x4F201988]),
    ("aca", [0x000001C2, 0x00000038, 0x01460000, 0x03900001, 0x04000006, 0x800209C0]),
    ("ad0", [0x05380179, 0x00000180, 0x30124000, 0xCE239100]),
    ("ad4", [0x22E18137, 0x224AA500, 0xCA204401]),
    ("ad7", [0x00000002, 0x0000A0B8, 0x0002042C, 0x00000001, 0x00122808, 0x00404A00]),
    ("add", [0x09390231, 0x21AD7520]),
    ("adf", [0x9C000019, 0x23040111, 0x02C60000, 0x00515D98]),
    ("ae3", [0x1C200016, 0x00E55000, 0xE2182300]),
    ("ae6", [0x1C400018, 0x20051101, 0x00000400, 0x5C010088]),
    ("af3", [0x20000017, 0x224AA500, 0xC0204801]),
    ("af6", [0x00000162, 0x0000A0B8, 0x0002444C, 0x00000001, 0x04122808, 0x00404A9C]),
    ("1787", [0x00000380, 0xCCC80000, 0x000000CF, 0x00500001, 0x00200000, 0x1C000000, 0x00000000]),
]


def rows():
    on = ENABLE + DELAY
    out = [("w%s_%s%d" % (q, f, p), on + mk463.kit(w, f == "B", p)) for q, w in WORDS for f in "AB" for p in (0, 1)]
    return out + [("j%s_%d" % (q, b), on + mk463.kit(bits(b) + w, False, 0)) for q, w in WORDS if len(w) > 2 for b in range(4)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out586"))
