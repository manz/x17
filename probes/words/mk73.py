"""Seventy-third round: does x04.yd also load its e?

10004004 00000582 00100000 20000000 00000839 32060000 (x04.yd R0, s7, e4: s7 <- Y:[e4]).  In an AAC
decoder (0x5E2) silicon also leaves e4 = 1, the Y value it loaded (x17 keeps e4 = 0x12A6).  Y:[V]
preset to 0x1357, e4 = V; slots 0 / 1 / 2 = e4, s7, e6 (e6 = 0x600 as a bystander).  Files
V = 0x700 and 0x12A6 (12 bytes each).

    python3 -I mk73.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

YD = [0x10004004, 0x00000582, 0x00100000, 0x20000000, 0x00000839, 0x32060000]


def kit(v):
    w = K.seeds() + K.asm("ldi s9, #0x1357") + K.store(9, v)
    w += K.asm("lde e4, #%#x" % v, "lde e6, #0x600") + [K.NOP, K.NOP] + YD + [K.NOP, K.NOP]
    return w + K.out_e(4, 0) + K.out_s(7, 1) + K.out_e(6, 2)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, v in enumerate((0x700, 0x12A6), 1):
            K.write(out, "yd_e4_%x" % v, kit(v))
            f.write("%d yd_e4_%x one 12\n" % (i, v))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out73"))
