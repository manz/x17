"""Four-hundred-and-sixty-fifth round: a run of words, word by word.

With 1602 the route stops at b54418d7 a002a006 ..; 094218d7 4002a001 .., 154118d9 1fc80003 .. and c6600019 080a8d01 .. have no form either.  Kit 463's
frame for each word (alone, A / B seeds, p all 0 / 1; Y:[e_k] = 0x0A00 + k / 0x0D00 + k,
X:[A_k] = 0x0E0000 + k).  QQQQ_S_P.  Read 292 bytes.  Wipe first.

    python3 -I mk465.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402

WORDS = [
    (0xB54418D7A002A006, [0xB54418D7, 0xA002A006, 0xD0005001]),
    (0x094218D74002A001, [0x094218D7, 0x4002A001, 0xC8105400]),
    (0x30000012A0060526, [0x30000012, 0xA0060526]),
    (0x154118D91FC80003, [0x154118D9, 0x1FC80003, 0x80D80001, 0xC0060000]),
    (0x8C200012A0018541, [0x8C200012, 0xA0018541]),
    (0x8C200012A0018521, [0x8C200012, 0xA0018521]),
    (0x000000020000000000180000, [0x00000002, 0x00000000, 0x00180000, 0x08300001, 0x00000000, 0x00001000]),
    (0x8000001820000006, [0x80000018, 0x20000006, 0x341E1208, 0xA052B000]),
    (0x0080001832243005, [0x00800018, 0x32243005, 0x00000000, 0x4222B800]),
    (0xC6600019080A8D01, [0xC6600019, 0x080A8D01, 0x00011008, 0x60528000]),
    (0x08F00019A40E0000, [0x08F00019, 0xA40E0000, 0x00000001, 0x40528000]),
    (0x10002019A4020800, [0x10002019, 0xA4020800, 0x08003000, 0x44528000]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, s, p), mk463.kit(w, s == "B", p)) for q, w in WORDS for s in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out465"))
