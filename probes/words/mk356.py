"""Three-hundred-and-fifty-sixth round: a run of words run whole, with markers around e8.

Silicon's packet 0 has Y:0x13BA = 1 by 00000003 09380020 .. (x17: 0); no single word of 00027557 0006a200 .., 00000017 36030080 .., 00000018 00040180 ..,
d005d8e6 stores through e8 (kit 355), so the loop that 80a00010 a80a0000 opens is run whole here: the words
caa0010b .. 40000005 copied to q 0x4CF (the same address mod 0x400), 80000010 30f87c05's jump replaced by a
plain jmp (and a nop) to the out.  Before it: Y:0x13A8 .. 0x13C3 <- 0xA0 + i, zero seeds, p all P.
  w_P       P = 0 or 1; R3 = 0 (the route's), so 189dd004 0002a504 .. gives e8 = 0x13BA.
  x_P       the same with R3 = 2 (e8 = 0x13BC).
Out: Y:0x13A8 .. 0x13C3 (slots 0 .. 27), then e8, e3, e4, e5, R3 (slots 28 .. 32).  An
unwritten out means the copy never reached it.  Read 132 bytes.  Wipe first.

    python3 -I mk356.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk330 import zero_seeds  # noqa: E402

AT = 0x4CF
LO, N = 0x13A8, 28
HEAD = [0xCAA0010B,
        0x189DD004, 0x0002A504, 0x0000006A, 0x00180000, 0x00000000, 0x41000000,
        0x80A00010, 0xA80A0000,
        0x00027557, 0x0006A200, 0x80040400,
        0x00000017, 0x36030080, 0x40002C06,
        0x00000018, 0x00040180, 0x89F00555, 0x86000001,
        0x40000005]
TAIL = [K.NOP, K.NOP]


def kit(p, r3):
    w = []
    for i in range(N):
        w += K.asm("ldi s9, #%#x" % (0xA0 + i)) + [K.NOP] + K.store(9, LO + i) + [K.NOP]
    w += zero_seeds() + K.asm(*K.p_all(p), "rimm R3, #%d" % r3) + [K.NOP] * 3
    assert len(w) <= AT
    w += [K.NOP] * (AT - len(w)) + HEAD
    out = AT + len(HEAD) + 2 + len(TAIL) + 8
    w += [0x4020000B | ((out - len(w)) & 0xFFFF) << 5, K.NOP] + TAIL
    w += [K.NOP] * (out - len(w))
    for i in range(N):
        w += K.asm("lde e2, #%#x" % (LO + i)) + [K.NOP] * 3 + K.asm("ldy s9, e2") + [K.NOP, K.NOP]
        w += K.out_s(9, i)
    for j, k in enumerate((8, 3, 4, 5)):
        w += K.out_e(k, N + j)
    w += K.out_r(3, N + 4)
    return w + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for name, r3 in (("w", 0), ("x", 2)):
            for p in (0, 1):
                i += 1
                K.write(out, "%s_%d" % (name, p), kit(p, r3))
                f.write("%d %s_%d one 132\n" % (i, name, p))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out356"))
