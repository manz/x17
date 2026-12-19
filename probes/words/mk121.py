"""Hundred-and-twenty-first round: 9ca5d6d5 20a39400's s5 write.

1334: 9ca5d6f5 20a38c00 sets s<h[24:21]> = s5 <- 1 beside its Y store and e1 load; mk43 / mk45:
9c85d055 20838c00 sets s4 <- 1.  In a longer program 9ca5d6d5 20a39400 (same shape, s5) also left
s5 = 1 where x17 left 0.  Is it the constant 1, or a read (Y:[V2] held 1 there)?
Each file: X / Y scrubbed by the host first; seeds (or zeroes), p all 0, s5 = 0x777, e1 = 0x40;
the word; slot 0 = s5, slot 1 = e1 (via s12).  Read 8 bytes.
  seeds   the usual seeds
  zeros   s1..s15, e2..e15, R1..R15 = 0 (s5 = 0x777, e1 = 0x40)

    python3 -I mk121.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORD = [0x9CA5D6D5, 0x20A39400]


def copy_e(k, d):
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def kit(zeros):
    w = K.seeds() + K.asm(*K.p_all(0))
    if zeros:
        w += K.asm(*["ldi s%d, #0" % k for k in range(1, 16)], *["lde e%d, #0" % k for k in range(2, 16)],
                   *["rimm R%d, #0" % k for k in range(1, 16)])
    w += K.asm("ldi s5, #0x777", "lde e1, #0x40") + [K.NOP, K.NOP] + WORD + [K.NOP, K.NOP, K.NOP]
    return w + copy_e(1, 12) + K.out_s(12, 1) + K.out_s(5, 0)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, zeros) in enumerate((("seeds", False), ("zeros", True)), 1):
            K.write(out, name, kit(zeros))
            f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out121"))
