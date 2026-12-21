"""Four-hundred-and-thirty-ninth round: every AAC route word from 0x1428 to 0x1463.

With 1581 / 1582 the route runs 0x10E3 .. 0x1116, jumps to 0x1428 and stops at 0x1442, a
word x17 refuses.  A sweep: each word alone, census.py's _a frame, gen.py (A) and
shifted (B) seeds, p all 0 (0) and all 1 (1).  PRED.txt alongside.
  QQQQ_S_P  word at AAC q 0xQQQQ, seeds S, p all P.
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
    (0x1428, [0xCB41A00B]),
    (0x1429, [0x44029E06]),
    (0x142A, [0x20029DEF, 0x20838000]),
    (0x142C, [0x20029E2F, 0x20438000]),
    (0x142E, [0x00029DD7, 0x37208000, 0xA0355202]),
    (0x1431, [0x20029DAF, 0x21438000]),
    (0x1433, [0x40400628]),
    (0x1434, []),
    (0x1435, []),
    (0x1436, []),
    (0x1437, [0xF4158810, 0x46140109]),
    (0x1439, [0x80146290, 0x4C160044]),
    (0x143B, [0x00280000, 0x00000000, 0xD001C000, 0xC0000000, 0x0600A080, 0xC6000030, 0x00000000]),
    (0x1442, [0x00000036, 0x01780838, 0x80001000]),
    (0x1445, [0x50025506]),
    (0x1446, [0x61966890, 0x46160000]),
    (0x1448, [0x3200200C]),
    (0x1449, [0x0A00000C]),
    (0x144A, [0x00000003, 0x00000000, 0x8694E000, 0x0800000C, 0x0004C000, 0x00200120]),
    (0x1450, [0x00021FD6, 0x07000006, 0x00010A00]),
    (0x1453, [0x4101E026]),
    (0x1454, [0x60002006]),
    (0x1455, [0x0201DFD4, 0x8202C103]),
    (0x1457, [0x98A80019, 0x00004500, 0x0840220A, 0x80000000]),
    (0x145B, [0x0040000F, 0xA1008000]),
    (0x145D, [0x8001DFF6, 0x00040003, 0xC0050424]),
    (0x1460, [0x070081C3, 0x00000128, 0x014C0000, 0x08001004, 0x04000000, 0x00100100]),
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
