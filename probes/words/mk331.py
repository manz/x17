"""Three-hundred-and-thirty-first round: a run of words as one block, 0c01b808's way out.

Silicon, packet 0, both arrivals at 882151c1 00000541 ..: p3 0, p7 0, p8 1; then 402ae407 with p3 1, 58027926 only
later.  Alone, 882151c1 00000541 .. writes p3 <- p7 & p8 (kit 330), which gives 0 there, and 0c01b808 (0c01b808,
br on p3 to + 0x37) would fall through to 58027926.  The block 9c029c95 30004219 .. 410002aa runs at q 0x400 as
in the image; markers: slot 0 <- 1 at 0x400 + (58027926 - 0xC08) (fall-through, by a jmp to q 0x600), 2 at
0x400 + (8014206b - 0xC08) (0c01b808's target).  Then p3 / p7 / p8 out.
  b_A_B_C   p7 = A, p8 = B, p3 = C, the other p clear, seeds as forms/gen.py.
Out marker, p3, p7, p8 (slots 0 .. 3).  Read 16 bytes.

    python3 -I mk331.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

BLOCK = [0x9C029C95, 0x30004219, 0x31166670, 0x46160000,
         0x882151C1, 0x00000541, 0x0380C0C0, 0x40000000, 0x00000060, 0x00001800, 0x00000000,
         0xE0F42670, 0x42160030, 0x0C01B808, 0xA4000010, 0xAA46000C, 0x410002AA]
AT = 0x400
FALL, TAKEN = AT + 0xC19 - 0xC08, AT + 0xC4C - 0xC08
FAR = 0x600


def marker(k):
    w = K.asm("ldi s9, #%d" % k) + [K.NOP] + K.out_s(9, 0)
    return w + K.out_p(3, 1) + K.out_p(7, 2) + K.out_p(8, 3) + K.asm("x17.halt")


def kit(a, b, c):
    w = K.seeds() + K.asm(*K.p_all(0))
    sets = [k for k, v in ((7, a), (8, b), (3, c)) if v]
    if sets:
        w += K.asm(*("x18.pset p%d" % k for k in sets))
    w += [K.NOP]
    w += [0x4020000B | ((AT - len(w)) & 0xFFFF) << 5, K.NOP, K.NOP]
    w += [K.NOP] * (AT - len(w)) + BLOCK
    assert len(w) == FALL
    w += [0x4020000B | ((FAR - len(w)) & 0xFFFF) << 5, K.NOP, K.NOP]
    w += [K.NOP] * (TAKEN - len(w)) + marker(2)
    return w + [K.NOP] * (FAR - len(w)) + marker(1)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for a in (0, 1):
            for b in (0, 1):
                for c in (0, 1):
                    i += 1
                    name = "b_%d_%d_%d" % (a, b, c)
                    K.write(out, name, kit(a, b, c))
                    f.write("%d %s one 16\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out331"))
