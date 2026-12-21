"""Four-hundred-and-sixty-fifth round: AAC 0x1C92 to 0x1CC4, word by word.

With 1602 the route stops at 0x1C92; 0x1C95, 0x1C9A and 0x1CB0 have no form either.  Kit 463's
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
    (0x1C92, [0xB54418D7, 0xA002A006, 0xD0005001]),
    (0x1C95, [0x094218D7, 0x4002A001, 0xC8105400]),
    (0x1C98, [0x30000012, 0xA0060526]),
    (0x1C9A, [0x154118D9, 0x1FC80003, 0x80D80001, 0xC0060000]),
    (0x1C9E, [0x8C200012, 0xA0018541]),
    (0x1CA0, [0x8C200012, 0xA0018521]),
    (0x1CA2, [0x00000002, 0x00000000, 0x00180000, 0x08300001, 0x00000000, 0x00001000]),
    (0x1CA8, [0x80000018, 0x20000006, 0x341E1208, 0xA052B000]),
    (0x1CAC, [0x00800018, 0x32243005, 0x00000000, 0x4222B800]),
    (0x1CB0, [0xC6600019, 0x080A8D01, 0x00011008, 0x60528000]),
    (0x1CB4, [0x08F00019, 0xA40E0000, 0x00000001, 0x40528000]),
    (0x1CB8, [0x10002019, 0xA4020800, 0x08003000, 0x44528000]),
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
