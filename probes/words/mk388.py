"""Three-hundred-and-eighty-eighth round: a run of words as the route runs it.

Kit 387: 8014206b with 0c01b808's jump and slots leaves R7 / A9 alone, yet on the route they turn 1
between the stubs before 8014206b and 236c8672 26180100.  Here the stretch from 0xC0C (x01, R slot from Y),
e0f42670 42160030 (ystm), 0c01b808's br, its slots a4000010 aa46000c / 410002aa, nops to the target, then 8014206b, 4c0215a6's lde
and 236c8672 26180100, so a late write from 0xC0C or e0f42670 42160030 lands where it does on the route.  Y at every
e1 .. e15 and one cell either side stored before the seeds in two patterns (1: 0x6000 | a[11:0],
2: 0x0A00 | a[7:0]), census.py's _a frame.
  run_S_Y_P   the stretch, seeds S, pattern Y, p all P.
  head_S_Y_P  882151c1 00000541 .. and e0f42670 42160030 only (then nops)."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

W882151C100000541 = [0x882151C1, 0x00000541, 0x0380C0C0, 0x40000000, 0x00000060, 0x00001800, 0x00000000]
WE0F4267042160030 = [0xE0F42670, 0x42160030]
BR = [0x0C01B808]
WA4000010AA46000C = [0xA4000010, 0xAA46000C]
W410002AA = [0x410002AA]
TAIL = [0x8014206B, 0x4C0215A6, 0x236C8672, 0x26180100]
FORMS = {
    "run": W882151C100000541 + WE0F4267042160030 + BR + WA4000010AA46000C + W410002AA + [K.NOP] * (0x37 - 4) + TAIL,
    "head": W882151C100000541 + WE0F4267042160030,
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


def kit(form, shift, y, p):
    pre = y_stores(shift, y) if y else []
    w = pre + C.seeds(shift) + K.asm(*K.p_all(p)) + [K.NOP] + FORMS[form] + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for form in FORMS:
            for shift, tag, y in ((False, "A", 1), (False, "A", 2), (True, "B", 1), (True, "B", 2)):
                for p in (0, 1):
                    i += 1
                    name = "%s_%s_%s_%d" % (form, tag, y, p)
                    K.write(out, name, kit(form, shift, y, p))
                    f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out388"))
