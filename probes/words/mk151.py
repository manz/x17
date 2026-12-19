"""Hundred-and-fifty-first round: the prefix-sum loop around c0400668.

In a longer program the bundles
  q+0  00000019 00100129 00000400 e4000403   s1 <- Y:[e2], e2 += 1
  q+4  00000018 88c00050 800380d9 06000000   Y:[e3] <- s1, e3 += 1, e6 -= 1
  q+8  00000019 fff00129 00000403 e4000403   s1 += Y:[e2], e2 += 1
  q+0xC c0400668                             (x17: no rule; an earlier read jumped +0x800)
ran 0x31 times on silicon (e6 0x2F -> 0xFFFF; a prefix sum stored at e3..), once in x17.
Here Y:[0x300 + k] = 1 (k = 0..15, through e1); e2 = 0x300, e3 = 0x400, e6 = N, s1 = 0; the four
bundles, then nops; slots 0..3 = e2, e3, e6, s1.  Read 16 bytes.  The pass count is e3 - 0x400.
  n2, n5      e6 = 2 / 5

    python3 -I mk151.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

BODY = [0x00000019, 0x00100129, 0x00000400, 0xE4000403, 0x00000018, 0x88C00050, 0x800380D9, 0x06000000,
        0x00000019, 0xFFF00129, 0x00000403, 0xE4000403, 0xC0400668]


def copy_e(k, d):
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def kit(n):
    w = K.seeds() + K.asm(*K.p_all(0), "ldi s9, #1")
    for k in range(16):
        w += K.store(9, 0x300 + k) + [K.NOP]
    w += K.asm("lde e2, #0x300", "lde e3, #0x400", "lde e6, #%d" % n, "ldi s1, #0") + [K.NOP, K.NOP] + BODY + [K.NOP] * 6
    w += copy_e(2, 12) + K.out_s(12, 0) + copy_e(3, 12) + K.out_s(12, 1) + copy_e(6, 12) + K.out_s(12, 2)
    return w + K.out_s(1, 3)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, n in enumerate((2, 5), 1):
            K.write(out, "n%d" % n, kit(n))
            f.write("%d n%d one 16\n" % (i, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out151"))
