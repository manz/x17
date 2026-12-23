"""Three-hundred-and-seventy-seventh round: the route's bcc pairs and dld with X seeded.

Kit 376: the Y loads read plain Y (the unwritten rows were the previous run's Y), but 08029550 60248281's s5 kept
0xFF859A (A) / 0xFFA91C (B) whatever Y held.  Here X at A4 and three cells either side (the bcc
pairs step A4) is stored before the seeds, 24-bit, in two patterns, and Y at e1 as in kit 376.
census.py's _a frame (73 slots, mark last), p all 0.
  QQQQ_S_Y  word at 0xQQQQ, seeds S (A gen.py, B shifted), Y pattern Y:
            w nothing stored, 1 X[a] <- 0x316000 | a[11:0], 2 X[a] <- 0xC50A00 | a[7:0]
            (Y at e1 +-1 as kit 376's patterns).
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
    (0x0802957060248181, [0x08029570, 0x60248181]),
    (0x080295D060248081, [0x080295D0, 0x60248081]),
    (0x0802961060248301, [0x08029610, 0x60248301]),
    (0x0802955060248301, [0x08029550, 0x60248301]),
    (0x41D23029, [0x41D23029]),
]
E_IDX = (1,)


def cells(shift):
    base = [(0x800 + 0x20 * k) if shift else (0x1000 + 0x10 * k) for k in E_IDX]
    return sorted({a + d for a in base for d in (-1, 0, 1)})


def pattern(y, a):
    return (0x6000 | (a & 0xFFF)) if y == 1 else (0x0A00 | (a & 0xFF))


def xpattern(y, a):
    return (0x316000 | (a & 0xFFF)) if y == 1 else (0xC50A00 | (a & 0xFF))


def y_stores(shift, y):
    w = []
    for a in cells(shift):
        w += K.asm("ldi s2, #%d" % pattern(y, a)) + [K.NOP] + K.store(2, a) + [K.NOP]
    a4 = 0x120 if shift else 0x240
    for a in range(a4 - 3, a4 + 4):
        w += K.asm(*K.load24(2, xpattern(y, a)), "lda A1, #%#x" % a, "stx A1, s2") + [K.NOP]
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
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out377"))
