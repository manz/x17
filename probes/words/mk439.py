"""Four-hundred-and-thirty-ninth round: a run of words.

With 1581 / 1582 the route runs 5d1d016d .. 50002029, jumps to cb41a00b and stops at 00000036 01780838 .., a
word x17 refuses.  A sweep: each word alone, census.py's _a frame, gen.py (A) and
shifted (B) seeds, p all 0 (0) and all 1 (1).  PRED.txt alongside.
  QQQQ_S_P  word at 0xQQQQ, seeds S, p all P.
Read 292 bytes.  Wipe first.

    python3 -I mk439.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk411  # noqa: E402

WORDS = [
    (0xCB41A00B, [0xCB41A00B]),
    (0x44029E0601, [0x44029E06]),
    (0x20029DEF2083800001, [0x20029DEF, 0x20838000]),
    (0x20029E2F2043800001, [0x20029E2F, 0x20438000]),
    (0x00029DD737208000, [0x00029DD7, 0x37208000, 0xA0355202]),
    (0x20029DAF2143800001, [0x20029DAF, 0x21438000]),
    (0x4040062802, [0x40400628]),
    (0x1434, []),
    (0x1435, []),
    (0x1436, []),
    (0xF415881046140109, [0xF4158810, 0x46140109]),
    (0x801462904C160044, [0x80146290, 0x4C160044]),
    (0x0028000000000000, [0x00280000, 0x00000000, 0xD001C000, 0xC0000000, 0x0600A080, 0xC6000030, 0x00000000]),
    (0x0000003601780838, [0x00000036, 0x01780838, 0x80001000]),
    (0x50025506, [0x50025506]),
    (0x6196689046160000, [0x61966890, 0x46160000]),
    (0x3200200C, [0x3200200C]),
    (0x0A00000C, [0x0A00000C]),
    (0x00000003000000008694E000, [0x00000003, 0x00000000, 0x8694E000, 0x0800000C, 0x0004C000, 0x00200120]),
    (0x00021FD607000006, [0x00021FD6, 0x07000006, 0x00010A00]),
    (0x4101E026, [0x4101E026]),
    (0x60002006, [0x60002006]),
    (0x0201DFD48202C103, [0x0201DFD4, 0x8202C103]),
    (0x98A8001900004500, [0x98A80019, 0x00004500, 0x0840220A, 0x80000000]),
    (0x0040000FA1008000, [0x0040000F, 0xA1008000]),
    (0x8001DFF600040003, [0x8001DFF6, 0x00040003, 0xC0050424]),
    (0x070081C300000128, [0x070081C3, 0x00000128, 0x014C0000, 0x08001004, 0x04000000, 0x00100100]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, s, p), mk411.kit(w, s == "B", p)) for q, w in WORDS for s in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out439"))
