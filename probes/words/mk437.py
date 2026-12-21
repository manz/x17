"""Four-hundred-and-thirty-seventh round: every AAC route word from 0x10E4 to 0x113C.

With 1577-1580 the route matches silicon through the 0x10DC scan (ck45's 0x10E3) and stops at
0x1100, a word x17 refuses.  A sweep: each word alone, census.py's _a frame, gen.py (A) and
shifted (B) seeds, p all 0 (0) and all 1 (1).  PRED.txt alongside.
  QQQQ_S_P  word at AAC q 0xQQQQ, seeds S, p all P.
Read 292 bytes.  Wipe first.

    python3 -I mk437.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk411  # noqa: E402

WORDS = [
    (0x10E4, [0x1C005808]),
    (0x10E5, [0x4300028A]),
    (0x10E6, [0x60A739D7, 0x0D000500, 0x000E0010]),
    (0x10E9, [0x000101C2, 0x00000000, 0x0000E000, 0x00080000, 0x00000808, 0xC0000024]),
    (0x10EF, [0x609E4004, 0x0044053A, 0x60180000, 0x20000000, 0x00000000, 0x03040000]),
    (0x10F5, [0x40003089]),
    (0x10F6, [0x54C0022A]),
    (0x10F7, [0x4D0181C5]),
    (0x10F8, [0x4E818325]),
    (0x10F9, [0x4D0181C5]),
    (0x10FA, [0x4E0181C5]),
    (0x10FB, [0x4C998125]),
    (0x10FC, [0x9C000016, 0x00000800, 0x86000004]),
    (0x10FF, [0x44200027]),
    (0x1100, [0xCC2C2107]),
    (0x1101, [0x40C00688]),
    (0x1102, [0x8045DA50, 0xE8420080]),
    (0x1104, [0x00000003, 0x08500000, 0x10000000, 0x08100000, 0x00000000, 0x00218000]),
    (0x110A, [0x4405DB46]),
    (0x110B, [0x4040022A]),
    (0x110C, [0xD414C210, 0x4C14022B]),
    (0x110E, [0x8C14202B]),
    (0x110F, [0x23C00012, 0x2C080028]),
    (0x1111, [0x1818B808]),
    (0x1112, [0x2C000019, 0x00060C16, 0x00022000, 0x21E40004]),
    (0x1116, [0x50002029]),
    (0x1117, [0x10A07FF3, 0x2C038305]),
    (0x1119, [0x0141A018, 0x40028074, 0x4004AA50, 0x00000000]),
    (0x111D, [0xD4000FD7, 0x14340000, 0x80007100]),
    (0x1120, [0x20000012, 0xAE9425A4]),
    (0x1122, [0x01400018, 0x00028005, 0x3FF02A00, 0x00050380]),
    (0x1126, [0x000E0002, 0x40000020, 0x86D0E001, 0x00100000, 0x0010C000, 0xC0860600]),
    (0x112C, [0x01000018, 0x40030075, 0x00808060, 0x00520380]),
    (0x1130, [0x08080004, 0x00000500, 0x00140001, 0x0008000A, 0x00140850, 0x25C00000]),
    (0x1136, [0x800213F9, 0x80140000, 0x01D40000, 0x00050000]),
    (0x113A, [0x1000400F, 0xA0201020]),
    (0x113C, [0x00A80000, 0x00380040, 0xB001C000, 0x2070000F, 0x71100610, 0x46000008, 0x00000000]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, s, p), mk411.kit(w, s == "B", p)) for q, w in WORDS for s in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out437"))
