"""Four-hundred-and-seventy-sixth round: which of 0201dfd4 8202c103 / 98a80019 00004500 .. writes e1.

ck77: e1 is 0x1600 on silicon at 0x145B and 0x14E7 in x17, clean at 00021fd6 07000006 ...  0x1453 / 0x1454 are
lda / lde; x17 reads 0x1455 as yagu e0 <- 0x100.  Kits have no e1 cell, so each row runs the word,
then firstprobe's s9 <- e1 copy (2d25d9cf 20000024): the s9 cell is the word's e1.  Frames: kit
463's A / B (p all 0) and kit 471's one-bit seeds u; QQQQ_none runs the copy alone.
Read 292 bytes.  Wipe first.

    python3 -I mk476.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk471  # noqa: E402

E1S9 = [0x2D25D9CF, 0x20000024, K.NOP]
WORDS = [
    (0x0201DFD48202C103, [0x0201DFD4, 0x8202C103]),
    (0x98A8001900004500, [0x98A80019, 0x00004500, 0x0840220A, 0x80000000]),
    (0x0000, []),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = []
    for q, w in WORDS:
        t = "%04x" % q if q else "none"
        rows += [("%s_%s" % (t, s), mk463.kit(w + [K.NOP] + E1S9, s == "B", 0)) for s in "AB"]
        rows += [("%s_u" % t, mk471.kit(w + [K.NOP] + E1S9, 1))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out476"))
