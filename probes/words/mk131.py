"""Hundred-and-thirty-first round: 1360's address write, R2 - i or e4 + 4?

28f64690 46860000 (ystm, fresh read of Y:[e4]) took e4 0x12A0 -> 0x12A4 with R2 = 0x12A6 in a longer
program: R2 - i (i = 2) and e4 + 4 agree there.  Here e4 = 0x300, R2 = 0x500, Y:[0x300] = 0x31
(through e1); the word; slots 0 / 1 = e4, e3.  Read 8 bytes.  e4 0x4FE: R2 - i; 0x304: e4 + 4.
  one   as found

    python3 -I mk131.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402


def copy_e(k, d):
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def kit():
    w = K.seeds() + K.asm(*K.p_all(0), "ldi s9, #0x31") + K.store(9, 0x300) + [K.NOP]
    w += K.asm("lde e4, #0x300", "rimm R2, #0x500") + [K.NOP, K.NOP, 0x28F64690, 0x46860000, K.NOP, K.NOP, K.NOP]
    return w + copy_e(4, 12) + K.out_s(12, 0) + copy_e(3, 12) + K.out_s(12, 1)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        K.write(out, "one", kit())
        f.write("1 one one 8\n")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out131"))
