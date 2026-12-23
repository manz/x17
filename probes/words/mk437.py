"""Four-hundred-and-thirty-seventh round: a run of words.

With 1577-1580 the route matches silicon through the 3282ad57 9802a076 .. scan (ck45's 5d1d016d) and stops at
0x1100, a word x17 refuses.  A sweep: each word alone, census.py's _a frame, gen.py (A) and
shifted (B) seeds, p all 0 (0) and all 1 (1).  PRED.txt alongside.
  QQQQ_S_P  word at 0xQQQQ, seeds S, p all P.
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
    (0x1C005808, [0x1C005808]),
    (0x4300028A01, [0x4300028A]),
    (0x60A739D70D000500, [0x60A739D7, 0x0D000500, 0x000E0010]),
    (0x000101C200000000, [0x000101C2, 0x00000000, 0x0000E000, 0x00080000, 0x00000808, 0xC0000024]),
    (0x609E40040044053A, [0x609E4004, 0x0044053A, 0x60180000, 0x20000000, 0x00000000, 0x03040000]),
    (0x40003089, [0x40003089]),
    (0x54C0022A, [0x54C0022A]),
    (0x4D0181C503, [0x4D0181C5]),
    (0x4E81832502, [0x4E818325]),
    (0x4D0181C504, [0x4D0181C5]),
    (0x4E0181C503, [0x4E0181C5]),
    (0x4C998125, [0x4C998125]),
    (0x9C00001600000800, [0x9C000016, 0x00000800, 0x86000004]),
    (0x44200027, [0x44200027]),
    (0xCC2C2107, [0xCC2C2107]),
    (0x40C00688, [0x40C00688]),
    (0x8045DA50E8420080, [0x8045DA50, 0xE8420080]),
    (0x0000000308500000, [0x00000003, 0x08500000, 0x10000000, 0x08100000, 0x00000000, 0x00218000]),
    (0x4405DB46, [0x4405DB46]),
    (0x4040022A, [0x4040022A]),
    (0xD414C2104C14022B, [0xD414C210, 0x4C14022B]),
    (0x8C14202B, [0x8C14202B]),
    (0x23C000122C080028, [0x23C00012, 0x2C080028]),
    (0x1818B808, [0x1818B808]),
    (0x2C00001900060C16, [0x2C000019, 0x00060C16, 0x00022000, 0x21E40004]),
    (0x50002029, [0x50002029]),
    (0x10A07FF32C038305, [0x10A07FF3, 0x2C038305]),
    (0x0141A01840028074, [0x0141A018, 0x40028074, 0x4004AA50, 0x00000000]),
    (0xD4000FD714340000, [0xD4000FD7, 0x14340000, 0x80007100]),
    (0x20000012AE9425A4, [0x20000012, 0xAE9425A4]),
    (0x0140001800028005, [0x01400018, 0x00028005, 0x3FF02A00, 0x00050380]),
    (0x000E000240000020, [0x000E0002, 0x40000020, 0x86D0E001, 0x00100000, 0x0010C000, 0xC0860600]),
    (0x0100001840030075, [0x01000018, 0x40030075, 0x00808060, 0x00520380]),
    (0x0808000400000500, [0x08080004, 0x00000500, 0x00140001, 0x0008000A, 0x00140850, 0x25C00000]),
    (0x800213F980140000, [0x800213F9, 0x80140000, 0x01D40000, 0x00050000]),
    (0x1000400FA0201020, [0x1000400F, 0xA0201020]),
    (0x00A8000000380040, [0x00A80000, 0x00380040, 0xB001C000, 0x2070000F, 0x71100610, 0x46000008, 0x00000000]),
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
