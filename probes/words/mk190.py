"""Hundred-and-ninetieth round: do the frames with 0xA13 in front of 0xA16 finish?

Kits 187 / 189: every frame running 0xA13, 0xA16, 0xA1C, 0xA22 back to back read the same slots as
the frame before it (mid_a12 = prog_a12 = big_no13, though their lde e4 differ and 0xA13's
A6 <- A12 shows nowhere), as if they never reached the readout.  Here every file first zeroes
slots 0..6 and writes slot 7 = 0x5A00 + n (started); the readout ends with slot 6 = 0xD000 + n (done).
  no13     0xA16, 0xA1C, 0xA22 from e3 0x2A70, e4 0x20 (control).
  adj      lde e4 #0x20 (50000406), 0xA13, 0xA16, 0xA1C, 0xA22 back to back.
  gap      lde e4 #0x20, 8 nops, 0xA13, 12 nops, 0xA16, 0xA1C, 0xA22.
  a13_16   lde e4 #0x20, 0xA13, 0xA16, then 12 nops (no loop).
  a13_lad  0xA13 in kit 178's ladder, p prog.  20 bytes (no markers).
All but a13_lad: A12 0x480, A6 0x260, s5 0x555, s6 0x666, p prog; slots s5, s6, e3, e4, A6, p9,
done, started.  32 bytes.
prog: x17's p at 0xA13 (p0..p4, p6, p8, p10, p12..p14).

    python3 -I mk190.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk180  # noqa: E402
from mk187 import PROG_P, W_A13, W_A16, W_A1C, W_A22, p_lines  # noqa: E402

LDE20 = [0x50000406]
NOPS = [K.NOP]


def slot(n, v):
    return K.asm(*K.load24(11, v)) + [K.NOP] + K.store(11, K.YOUT + 2 * n) + [K.NOP]


def frame(n, over, words):
    w = K.seeds()
    for k in range(7):
        w += slot(k, 0)
    w += slot(7, 0x5A00 + n)
    pre = ["lda A12, #0x480", "lda A6, #0x260", "ldi s5, #0x555", "ldi s6, #0x666", *over, *p_lines(0, PROG_P)]
    w += K.asm(*pre) + [K.NOP] * 8
    for word in words:
        w += word
    w += [K.NOP] * 12
    w += K.out_s(5, 0) + K.out_s(6, 1) + K.out_e(3, 2) + K.out_e(4, 3) + K.out_a(6, 4) + K.out_p(9, 5)
    return w + slot(6, 0xD000 + n)


def main(out):
    os.makedirs(out, exist_ok=True)
    mk180.WORD = W_A13  # mk180.lad reads its module's WORD
    files = (
        ("no13", frame(1, ("lde e3, #0x2a70", "lde e4, #0x20"), (W_A16, W_A1C, W_A22)), 32),
        ("adj", frame(2, (), (LDE20, W_A13, W_A16, W_A1C, W_A22)), 32),
        ("gap", frame(3, (), (LDE20, NOPS * 8, W_A13, NOPS * 12, W_A16, W_A1C, W_A22)), 32),
        ("a13_16", frame(4, (), (LDE20, W_A13, W_A16)), 32),
        ("a13_lad", mk180.lad(0, PROG_P), 20),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, n) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one %d\n" % (i, name, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out190"))
