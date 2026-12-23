"""Three-hundred-and-eighty-fourth round: 00000000 08b402c8 .. alone, with Y seeded.

ck18: between 00600057 00048000 .. and 4025d96f 20000044 silicon writes e2 <- 0x10BB (e9 0x10BA + 1?), R7 and A9 <- 1 (the
Y word A7 holds) and stores 8 at Y:[0x13C8]; x17 runs 00000000 08b402c8 ..'s 00000000 08b402c8 00000000 a0100003
40300412 06000000 00000000 (x00, ctl 3 on p4, out of the census: its row has a mnemonic) as
e9 <- 0, R5 <- 0 only.  Here Y at every e1 .. e15 and one cell either side is stored before the
seeds, in two patterns.  census.py's _a frame (73 slots, mark last), p all 0 (p4 set jumps).
  QQQQ_S_Y  word at 0xQQQQ, seeds S (A gen.py, B shifted), Y pattern Y:
            w nothing stored (the runner's wipe), 1 Y[a] <- 0x6000 | a[11:0], 2 Y[a] <- 0x0A00 | a[7:0].
Read 292 bytes.  Wipe first.

    python3 -I mk376.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

WORDS = [
    (0x0000000008B402C8, [0x00000000, 0x08B402C8, 0x00000000, 0xA0100003, 0x40300412, 0x06000000, 0x00000000]),
]
E_IDX = tuple(range(1, 16))


def cells(shift):
    base = [(0x800 + 0x20 * k) if shift else (0x1000 + 0x10 * k) for k in E_IDX]
    return sorted({a + d for a in base for d in (-1, 0, 1)})


def pattern(y, a):
    return (0x6000 | (a & 0xFFF)) if y == 1 else (0x0A00 | (a & 0xFF))


def y_stores(shift, y):
    w = []
    for a in cells(shift):
        w += K.asm("ldi s2, #%d" % pattern(y, a)) + [K.NOP] + K.store(2, a) + [K.NOP]
    return w


def kit(word, shift, y):
    pre = y_stores(shift, y) if y else []
    w = pre + C.seeds(shift) + K.asm(*K.p_all(0)) + [K.NOP] + list(word) + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for q, word in WORDS:
            for shift, tag, y in ((False, "A", "w"), (False, "A", 1), (False, "A", 2), (True, "B", 1), (True, "B", 2)):
                i += 1
                name = "%04x_%s_%s" % (q, tag, y)
                K.write(out, name, kit(word, shift, 0 if y == "w" else y))
                f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out384"))
