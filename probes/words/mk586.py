"""Five-hundred-and-eighty-sixth round: a run of words and a run of words word by word.

The words packet 3 runs there that no kit has read.  x17 takes 0000c000 41aea000 ..'s jump to a4151010 50140136, silicon does
not (ck145: p1 0 at 18002017 a0020592 ..).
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
    ("c01460104084013b", [0xC0146010, 0x4084013B]),
    ("5e00028a", [0x5E00028A]),
    ("441568104614012a", [0x44156810, 0x4614012A]),
    ("9800100400000501", [0x98001004, 0x00000501, 0x00100000, 0x20000000, 0x0000082A, 0x32060000]),
    ("0000400200000000", [0x00004002, 0x00000000, 0x00002000, 0x20000000, 0x00008818, 0x00001000]),
    ("0000c00041aea000", [0x0000C000, 0x41AEA000, 0x00000000, 0xA0000003, 0x10000000, 0x02000000, 0x37001002]),
    ("409dd0010002a502", [0x409DD001, 0x0002A502, 0xE8008000, 0x00000100, 0x00000001, 0xC2000900, 0x17000000]),
    ("a015101040140136", [0xA0151010, 0x40140136]),
    ("0004111040173000", [0x00041110, 0x40173000]),
    ("18002017a0020592", [0x18002017, 0xA0020592, 0x6025B800]),
    ("2000601728002500", [0x20006017, 0x28002500, 0x00000C00]),
    ("414002aa", [0x414002AA]),
    ("00e5d92f20000105", [0x00E5D92F, 0x20000105]),
    ("a6e5d8ef32f1ec84", [0xA6E5D8EF, 0x32F1EC84]),
    ("04156ab04417712a", [0x04156AB0, 0x4417712A]),
    ("80152aab", [0x80152AAB]),
    ("8013a22b", [0x8013A22B]),
    ("40002cc9", [0x40002CC9]),
    ("40200227", [0x40200227]),
    ("00000010a0663220", [0x00000010, 0xA0663220]),
    ("abc", [0x98A54E13, 0x23AC7B02]),
    ("abe", [0x093A5019, 0xA4020000, 0x00000007, 0x40528000]),
    ("8420001908028838", [0x84200019, 0x08028838, 0x00001600, 0x6E028000]),
    ("9c0238b8a2750102", [0x9C0238B8, 0xA2750102, 0x00000400, 0x4F201988]),
    ("aca", [0x000001C2, 0x00000038, 0x01460000, 0x03900001, 0x04000006, 0x800209C0]),
    ("0538017900000180", [0x05380179, 0x00000180, 0x30124000, 0xCE239100]),
    ("22e18137224aa500", [0x22E18137, 0x224AA500, 0xCA204401]),
    ("000000020000a0b8", [0x00000002, 0x0000A0B8, 0x0002042C, 0x00000001, 0x00122808, 0x00404A00]),
    ("add", [0x09390231, 0x21AD7520]),
    ("adf", [0x9C000019, 0x23040111, 0x02C60000, 0x00515D98]),
    ("1c20001600e55000", [0x1C200016, 0x00E55000, 0xE2182300]),
    ("1c40001820051101", [0x1C400018, 0x20051101, 0x00000400, 0x5C010088]),
    ("20000017224aa500", [0x20000017, 0x224AA500, 0xC0204801]),
    ("000001620000a0b8", [0x00000162, 0x0000A0B8, 0x0002444C, 0x00000001, 0x04122808, 0x00404A9C]),
    ("00000380ccc80000", [0x00000380, 0xCCC80000, 0x000000CF, 0x00500001, 0x00200000, 0x1C000000, 0x00000000]),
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
