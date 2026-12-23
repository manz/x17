"""Hundred-and-fiftieth round: the x02 00000002 00000000 0000a000 91880000 00004001 00001800's e3.

R1 <- Y:[e2] as x17 has it; in a longer program e3 also went 0x31 -> 0x30.  x03's counter (fact
349) is e<2 * w4[2:0] + w3[31]> <- e<w3[26:23]> - 1: here e<2 * 1 + 1> = e3 <- e<3> - 1.
Each file: seeds, p all 0, e3 = 0x300, e5 = 0x555, A7 = 0x500, e2 = 0x100, Y:[0x100] = 0x123
(through e1); the word; slots 0 / 1 / 2 = e3, R1, A7.  Read 12 bytes.
  as_found                   (e3 0x2FF: the counter; 000001d6 90904000 ..: A7 - 1; 0x30: a constant)
  src5      w3 = 92880000    (w3[26:23] = 5: e3 0x554)

    python3 -I mk150.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402


def copy_e(k, d):
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def kit(w3):
    word = [0x00000002, 0x00000000, 0x0000A000, w3, 0x00004001, 0x00001800]
    w = K.seeds() + K.asm(*K.p_all(0), "ldi s9, #0x123") + K.store(9, 0x100) + [K.NOP]
    w += K.asm("lde e3, #0x300", "lde e5, #0x555", "lde e2, #0x100", "lda A7, #0x500") + [K.NOP, K.NOP] + word + [K.NOP, K.NOP, K.NOP]
    return w + K.out_r(1, 1) + copy_e(3, 12) + K.out_s(12, 0) + K.out_a(7, 2)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w3) in enumerate((("as_found", 0x91880000), ("src5", 0x92880000)), 1):
            K.write(out, name, kit(w3))
            f.write("%d %s one 12\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out150"))
