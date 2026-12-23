"""Three-hundred-and-thirty-third round: 18000019 00045000 ..'s p8 input.

Kit 330: 18000019 00045000 .. (18000019 00045000 00000008 27a00000; listing x19imm, R2 <- Y:[e3]) sets p8 from
all clear on gen.py seeds (e3 0x1030) and leaves it 0 on zero seeds; from all set it cleared p8
on zero seeds.  In play it runs with e3 = 4 and Y:4 = 0x10, and silicon has p8 1 after it.
  e_E_Y_P   e3 = E, Y:[E] = Y (stored first), p all P, then 18000019 00045000 ...  Every other seed 0.
Out p8, R2, e3 (slots 0 .. 2).  Read 12 bytes.

    python3 -I mk333.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk330 import zero_seeds  # noqa: E402

W1800001900045000 = [0x18000019, 0x00045000, 0x00000008, 0x27A00000]
CASES = [(0, 0), (0, 0x10), (4, 0), (4, 0x10), (0x1030, 0), (0x1030, 0x10), (0x1030, 0xFFFF), (4, 0x8000)]


def kit(e3, y, p):
    w = zero_seeds() + K.asm("ldi s9, #%d" % (y - 0x10000 if y & 0x8000 else y)) + [K.NOP]
    w += K.store(9, e3) + [K.NOP]
    w += zero_seeds() + K.asm(*K.p_all(p)) + K.asm("lde e3, #%#x" % e3) + [K.NOP] * 3
    w += W1800001900045000 + [K.NOP] * 3
    return w + K.out_p(8, 0) + K.out_r(2, 1) + K.out_e(3, 2) + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for e3, y in CASES:
            for p in (0, 1):
                i += 1
                name = "e_%x_%x_%d" % (e3, y, p)
                K.write(out, name, kit(e3, y, p))
                f.write("%d %s one 12\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out333"))
