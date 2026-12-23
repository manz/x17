"""Three-hundred-and-eighty-ninth round: 00028a38 66740000 .. / 00400018 19c28000 .. / 00000162 00000000 ..'s loads and 1fa4f332 28100000's p.

Census t1: 00028a38 66740000 000000a6 4e229380 writes A5 and 00000162 00000000 .. (00000162 00000000
00044000 38000000 08000810 300410ac) writes s2 / A2 with seed-dependent stale words, 00400018 19c28000 ..
(00400018 19c28000 0002a500 0e003800) s2 <- 0x91 (X:[A5] in x17's reading).  Here Y at every
e1 .. e15 and X at every A1 .. A15, one cell either side, are stored before the seeds in two
patterns, so each load shows its cell.  census.py's _a frame, p all 0.
  QQQQ_S_Y     word at 0xQQQQ, seeds S, pattern Y (1: Y 0x6000 | a[11:0], X 0x316000 |
               a[11:0]; 2: Y 0x0A00 | a[7:0], X 0xC50A00 | a[7:0]).
And 1538's split: 1fa4f332 28100000 (1fa4f332 28100000, cond 29 on A7) set p4 where the cond was false.
  0c91_A7_P    A7 <- A7 (0, 1, 0x8000, 5), p all P: constant 1 sets p4 always, NOT cond only for
               A7 > 0 (signed 16).
Read 292 bytes.  Wipe first.

    python3 -I mk389.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

WORDS = [
    (0x00028A3866740000, [0x00028A38, 0x66740000, 0x000000A6, 0x4E229380]),
    (0x0040001819C28000, [0x00400018, 0x19C28000, 0x0002A500, 0x0E003800]),
    (0x00000162000000000004400038000000, [0x00000162, 0x00000000, 0x00044000, 0x38000000, 0x08000810, 0x300410AC]),
]
W1FA4F33228100000 = [0x1FA4F332, 0x28100000]
IDX = range(1, 16)


def ycells(shift):
    base = [(0x800 + 0x20 * k) if shift else (0x1000 + 0x10 * k) for k in IDX]
    return sorted({a + d for a in base for d in (-1, 0, 1)})


def xcells(shift):
    base = [(0x100 + 0x8 * k) if shift else (0x200 + 0x10 * k) for k in IDX]
    return sorted({a + d for a in base for d in (-1, 0, 1)})


def stores(shift, y):
    w = []
    for a in ycells(shift):
        v = (0x6000 | (a & 0xFFF)) if y == 1 else (0x0A00 | (a & 0xFF))
        w += K.asm("ldi s2, #%d" % v) + [K.NOP] + K.store(2, a) + [K.NOP]
    for a in xcells(shift):
        v = (0x316000 | (a & 0xFFF)) if y == 1 else (0xC50A00 | (a & 0xFF))
        w += K.asm(*K.load24(2, v), "lda A1, #%#x" % a, "stx A1, s2") + [K.NOP]
    return w


def kit(word, shift, y, extra=(), p=0):
    pre = stores(shift, y) if y else []
    w = pre + C.seeds(shift) + K.asm(*extra, *K.p_all(p)) + [K.NOP] + list(word) + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for q, word in WORDS:
            for shift, tag, y in ((False, "A", 1), (False, "A", 2), (True, "B", 1), (True, "B", 2)):
                i += 1
                name = "%04x_%s_%s" % (q, tag, y)
                K.write(out, name, kit(word, shift, y))
                f.write("%d %s one 292\n" % (i, name))
        for a7 in (0, 1, 0x8000, 5):
            for p in (0, 1):
                i += 1
                name = "0c91_%x_%d" % (a7, p)
                K.write(out, name, kit(W1FA4F33228100000, False, 0, ("lda A7, #%#x" % a7,), p))
                f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out389"))
