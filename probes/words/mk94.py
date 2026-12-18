"""Ninety-fourth round: where does 00000002 00000008 06806000 18000000 0000c868 30821000's e1 come from?

x17 runs it as a Y read through e<w4[8:5]> = e3 (and p3 <- 1) and leaves e1; silicon also changes
e1 (to 0 where Y:[e3] = 0).  Each file: seeds, p all 0, e1 = 0x2EB7, e3 = V, Y:[0x7E0] = 0x1234,
Y:[0x7E1] = 0, then the word; slots 0..3 = e1, e3, p3, s1 (16 bytes).
  y1234  e3 = 0x7E0 (Y = 0x1234)
  y0     e3 = 0x7E1 (Y = 0)

    python3 -I mk94.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W = [0x00000002, 0x00000008, 0x06806000, 0x18000000, 0x0000C868, 0x30821000]


def kit(e3):
    w = K.seeds() + K.asm("ldi s9, #0x1234") + K.store(9, 0x7E0) + K.asm("ldi s9, #0") + K.store(9, 0x7E1)
    w += K.asm(*K.p_all(0)) + K.asm("lde e1, #0x2eb7", "lde e3, #%#x" % e3) + [K.NOP, K.NOP] + W + [K.NOP, K.NOP, K.NOP]
    return w + K.out_e(1, 0) + K.out_e(3, 1) + K.out_p(3, 2) + K.out_s(1, 3)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, e3) in enumerate((("y1234", 0x7E0), ("y0", 0x7E1)), 1):
            K.write(out, name, kit(e3))
            f.write("%d %s one 16\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out94"))
