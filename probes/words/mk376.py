"""Three-hundred-and-seventy-sixth round: the route's one-syllable Y loads with Y seeded.

Kit 375's rows at 40c0026a, 4180022a, 4180028a, 40002aa9, 40002889 and 08029550 60248281 load s6 / s7's value or 0x43F7 where
x17, reading cells the kit never wrote, gives 0.  Here Y at e1, e3, e4 and e5 and one cell either
side is stored before the seeds, in two patterns: if the loaded value follows the pattern the word
reads Y, if it stays put it reads a latch.  census.py's _a frame (73 slots, mark last), p all 0.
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
    (0x0802955060248281, [0x08029550, 0x60248281]),
    (0x40C0026A, [0x40C0026A]),
    (0x4180022A02, [0x4180022A]),
    (0x4180028A01, [0x4180028A]),
    (0x4000288902, [0x40002889]),
    (0x40002AA903, [0x40002AA9]),
]
E_IDX = (1, 3, 4, 5)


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
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out376"))
