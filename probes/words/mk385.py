"""Three-hundred-and-eighty-fifth round: a run of words's unmeasured words alone, Y seeded.

ck19: R7 = A9 = 1 by 9ca07fd3 20000a03 (0x480 at 8014206b) and Y:[0x13C8] <- 8 (s3's value from 0xC5E) between
00004000 00340000 .. and a0000019 00040600 .., neither in x17.  The tier-2 words 4100026a (ldy.r), 10000014 826c8705 (yagu), 4154a670 48160000 (bcc) and
the loop words c0000003 20180001 .. (its entry, w5 bits 21 / 13 / 10 / 9 beside c0000003 20000001 ..'s), 20f4a070 406e0000, 6a000019 00070816 .. run alone
here with Y at every e1 .. e15 and one cell either side stored before the seeds, in two
patterns.  census.py's _a frame (73 slots, mark last), p all 0 (no jump taken).  A store shows
only in Y: peek e<k> +- 1 after the run for s<k>'s seed."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

WORDS = [
    (0x4100026A, [0x4100026A]),
    (0x10000014826C8705, [0x10000014, 0x826C8705]),
    (0x4154A67048160000, [0x4154A670, 0x48160000]),
    (0xC000000320180001, [0xC0000003, 0x20180001, 0x180E6000, 0xA2800007, 0x00004002, 0x003CE600]),
    (0x20F4A070406E0000, [0x20F4A070, 0x406E0000]),
    (0x6A00001900070816, [0x6A000019, 0x00070816, 0x00022008, 0x27D38000]),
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
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out385"))
