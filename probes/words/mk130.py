"""Hundred-and-thirtieth round: the address e of an x01 Y load.

100031c1 4e54058a 00024280 80000003 00000081 00001800 00000000 (x01; R12 <- Y:[e<w4[8:5]> = e4];
head[26:11] = 6, w1[10:7] = 11, the "y - i" code) left e4 0x12A6 -> 0x12A0 in a longer program,
6 down.  Each file: seeds, p all 0, e4 = 0x300, Y:[0x300] = 0x1234 (through e1); the word;
slots 0 / 1 = e4, R12.  Read 8 bytes.
  i6     as found                       (e4 0x2FA if e4 <- e4 - #)
  i10    head 100081c1 (# = 0x10)       (0x2F0)

    python3 -I mk130.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

REST = [0x4E54058A, 0x00024280, 0x80000003, 0x00000081, 0x00001800, 0x00000000]


def copy_e(k, d):
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def kit(head):
    w = K.seeds() + K.asm(*K.p_all(0), "ldi s9, #0x1234") + K.store(9, 0x300) + [K.NOP]
    w += K.asm("lde e4, #0x300") + [K.NOP, K.NOP, head] + REST + [K.NOP, K.NOP, K.NOP]
    return w + copy_e(4, 12) + K.out_s(12, 0) + K.out_r(12, 1)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, head) in enumerate((("i6", 0x100031C1), ("i10", 0x100081C1)), 1):
            K.write(out, name, kit(head))
            f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out130"))
