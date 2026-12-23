"""Four-hundred-and-fifty-fourth round: a run of words, word by word.

ck57: x17 runs this stretch with generic forms and is off at 00000018 c0000006 .. (e4, R1, R2, R8, A5, A7, p1)
and at 06600019 08088d00 ...  A sweep, kit 445's shape: each word alone, census.py's _a frame, gen.py (A) and
shifted (B) seeds, p all 0 (0) and all 1 (1).  QQQQ_S_P.  Read 292 bytes.  Wipe first.

    python3 -I mk454.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk411  # noqa: E402

WORDS = [
    (0x07C0001222084000, [0x07C00012, 0x22084000]),
    (0x00029DD60178000B, [0x00029DD6, 0x0178000B, 0x80000E00]),
    (0x50029E26, [0x50029E26]),
    (0x8010A0CB, [0x8010A0CB]),
    (0x0000000FA0201008, [0x0000000F, 0xA0201008]),
    (0x84A29DB362240303, [0x84A29DB3, 0x62240303]),
    (0x3414401050140000, [0x34144010, 0x50140000]),
    (0x00B50890401601E0, [0x00B50890, 0x401601E0]),
    (0x00000018C0000006, [0x00000018, 0xC0000006, 0x341E0008, 0xA0508800]),
    (0x0000000200000030, [0x00000002, 0x00000030, 0x015A0000, 0x30080005, 0x00000000, 0x00021000]),
    (0x0000000200000020, [0x00000002, 0x00000020, 0x00860000, 0x20380001, 0x00000000, 0x00421000]),
    (0x14402492A0100001, [0x14402492, 0xA0100001]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, s, p), mk411.kit(w, s == "B", p)) for q, w in WORDS for s in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out454"))
