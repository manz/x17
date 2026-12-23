"""Three-hundred-and-forty-first round: 609e1017 00000d32 ..'s e4 / R1 input.

Kit 340: 609e1017 00000d32 6001e004 writes e4 and R1 <- 0x43CE on gen.py seeds and
0x258E on the shifted ones, whatever p.  Both fit R12 + 0x13C2 (0x13C2 = w0[26:11]) and also
4 * e7 + 0x20E; nothing else of one or two registers does.  Every seed 0 but one register:
  r_V       R12 = V.
  e_V       e7 = V.
V in 0, 1, 0x100, 0x7FFF, 0xFFFF; p all 0.  Out e4, R1 (slots 0, 1).  Read 8 bytes.  Wipe first.

    python3 -I mk341.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk330 import zero_seeds  # noqa: E402

WORD = [0x609E1017, 0x00000D32, 0x6001E004]
VALUES = (0, 1, 0x100, 0x7FFF, 0xFFFF)


def kit(reg, v):
    w = zero_seeds() + K.asm(*K.p_all(0))
    w += K.asm("rimm R12, #%#x" % v) if reg == "r" else K.asm("lde e7, #%#x" % v)
    w += [K.NOP] * 3 + WORD + [K.NOP] * 3
    return w + K.out_e(4, 0) + K.out_r(1, 1) + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for reg in ("r", "e"):
            for v in VALUES:
                i += 1
                name = "%s_%x" % (reg, v)
                K.write(out, name, kit(reg, v))
                f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out341"))
