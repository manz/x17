"""Hundred-and-thirty-second round: the e2 write of x04 10004004 00000582 00100000 20000000 00000839 32060000.

In a longer program it left e2 = 0x129E beside s7 <- Y:[e4 = 0x12A4] (as x17), with R2 = 0x12A6:
R2 - head[26:11] (8; w1[10:7] = 11, y - i) and e4 - 6 both give 0x129E.  Here e4 = 0x300,
R2 = 0x500, e2 = 0x1020, Y:[0x300] = 0x31 (through e1); the word; slots 0 / 1 / 2 = e2, e4, s7.
Read 12 bytes.  e2 0x4F8: R2 - #; 0x2FA: e4 - 6.
  one   as found

    python3 -I mk132.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORD = [0x10004004, 0x00000582, 0x00100000, 0x20000000, 0x00000839, 0x32060000]


def copy_e(k, d):
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def kit():
    w = K.seeds() + K.asm(*K.p_all(0), "ldi s9, #0x31") + K.store(9, 0x300) + [K.NOP]
    w += K.asm("lde e4, #0x300", "lde e2, #0x1020", "rimm R2, #0x500") + [K.NOP, K.NOP] + WORD + [K.NOP, K.NOP, K.NOP]
    return w + copy_e(2, 12) + K.out_s(12, 0) + copy_e(4, 12) + K.out_s(12, 1) + K.out_s(7, 2)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        K.write(out, "one", kit())
        f.write("1 one one 12\n")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out132"))
