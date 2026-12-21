"""Three-hundred-and-eighty-seventh round: AAC 0xC4C in its route context.

ck20 / ck16: R7 = A9 <- 1 (Y:[0x12A4] on the route) inside the 0xC4C bundle (8014206b), where the
census ran it alone and saw only A8 <- Y:[e3].  0xC4C is the landing of 0xC15's br #3, #0x37
(0c01b808), whose delay slots are 0xC16 (a4000010 aa46000c) and 0xC18 (410002aa, ldy.r s0, e5,
R4).  Rows, each with Y at every e1 .. e15 and one cell either side stored before the seeds in
two patterns (1: 0x6000 | a[11:0], 2: 0x0A00 | a[7:0]), census.py's _a frame, p all 0:
  alone_S_Y   0xC4C alone.
  slots_S_Y   0xC16, 0xC18, then 0xC4C.
  jump_S_Y    0xC15's br, 0xC16, 0xC18, nops to the br's target, 0xC4C there."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

BR = [0x0C01B808]
C16 = [0xA4000010, 0xAA46000C]
C18 = [0x410002AA]
C4C = [0x8014206B]
FORMS = {
    "alone": C4C,
    "slots": C16 + C18 + C4C,
    "jump": BR + C16 + C18 + [K.NOP] * (0x37 - 4) + C4C,
}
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


def kit(form, shift, y):
    pre = y_stores(shift, y) if y else []
    w = pre + C.seeds(shift) + K.asm(*K.p_all(0)) + [K.NOP] + FORMS[form] + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for form in FORMS:
            for shift, tag, y in ((False, "A", 1), (False, "A", 2), (True, "B", 1), (True, "B", 2)):
                i += 1
                name = "%s_%s_%s" % (form, tag, y)
                K.write(out, name, kit(form, shift, y))
                f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out387"))
