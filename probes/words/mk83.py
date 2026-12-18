"""Eighty-third round: does 0x68B clear p2 / p3?

3034c0b0 4ca60008 (0x10 with a class-010 second; x17: R6 <- 0, A1 <- 0x144E, p2 <- 0, p3 <- 0,
reading Y:0x80).  Silicon in a decoder: R6 0, A1 0x68 -> 0, p2 / p3 stay 1.  p all 1, R6 = 0x13CB;
slots 0..3 = p2, p3, R6, A1 (16 bytes).
  w68b_y0_a0, w68b_y0_a68, w68b_y5_a0, w68b_y5_a68: Y:0x80 = 0 / 5, A1 = 0 / 0x68

    python3 -I mk83.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W = [0x3034C0B0, 0x4CA60008]


def kit(y, a1):
    w = K.seeds() + K.asm("ldi s9, #%d" % y) + K.store(9, 0x80)
    w += K.asm("rimm R6, #0x13cb", "lda A1, #%#x" % a1) + K.asm(*K.p_all(1)) + [K.NOP, K.NOP] + W + [K.NOP, K.NOP, K.NOP]
    return w + K.out_p(2, 0) + K.out_p(3, 1) + K.out_r(6, 2) + K.out_a(1, 3)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for y in (0, 5):
            for a1 in (0, 0x68):
                i += 1
                K.write(out, "w68b_y%d_a%x" % (y, a1), kit(y, a1))
                f.write("%d w68b_y%d_a%x one 16\n" % (i, y, a1))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out83"))
