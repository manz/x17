"""Hundred-and-eighty-eighth round: 0000f800 01800018 ..'s delay slots alone, and 990281e3 a0000119 ..'s loop count against e4 and Y.

Kit 187: 0000f800 01800018 .. writes s7 0x1F, e3 0 and jumps +0x60, yet silicon has e3 = R3 = 0x480, e5 0 at 60000c86,
so the slots 0e019014 82600703 / 0000000f a0205828 (or 60000c86 / b0a07fd3 20001200) write them.  Its seq files ran 990281e3 a0000119 ..'s loop 0x1F
steps with e4 0x1D at the loop, and seq10 (e4 0xD there) ended identically.
  a39_full   0e019014 82600703 0e019014 82600703 alone, kit 177's frame (69 slots), p prog.  276 bytes.
  a3b_full   0000000f a0205828 0000000f a0205828 alone, same.  276 bytes.
  a39_a3b    both back to back, same.  276 bytes.
Loop files: 00000003 00300120 .., 190281e3 00180118 .., 990281e3 a0000119 .. back to back from e3 0x2A70, e4 E, Y:[0x2A70 + i] for i < 0xC0
as below (written first), A6 0x260, s5 0x555, s6 0x666, p prog; slots s5, s6, e3, e4, A6, p9.  24 B.
  y1_e1f     Y 0x1100 + i, e4 0x1F   (kit 187's seq_no13 again)
  y1_e05     Y 0x1100 + i, e4 0x5
  y1_e80     Y 0x1100 + i, e4 0x80
  y2_e1f     Y 0x2200 + 2i, e4 0x1F
  yz_e1f     Y 0x1100 + i but Y:[0x2A80] = 0, e4 0x1F
  y1_e1f_e3  Y 0x1100 + i, e4 0x1F, e3 0x2A90 (the walk starts 0x20 further in)
prog: x17's p at 0c054e17 18069200 .. (p0..p4, p6, p8, p10, p12..p14).

    python3 -I mk188.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk187 import PROG_P, W_0000000300300120, W_190281E300180118, W_990281E3A0000119, full, p_lines  # noqa: E402

W_0E01901482600703 = [0x0E019014, 0x82600703]
W_0000000FA0205828 = [0x0000000F, 0xA0205828]
N = 0xC0


def y1(i):
    return 0x1100 + i


def y2(i):
    return 0x2200 + 2 * i


def yz(i):
    return 0 if i == 0x10 else 0x1100 + i


def loop(ypat, e4, e3=0x2A70):
    w = K.seeds()
    for i in range(N):
        w += K.asm(*K.load24(11, ypat(i))) + [K.NOP] + K.store(11, 0x2A70 + i) + [K.NOP]
    pre = ["lda A6, #0x260", "ldi s5, #0x555", "ldi s6, #0x666", "lde e3, #%#x" % e3, "lde e4, #%#x" % e4,
           *p_lines(0, PROG_P)]
    w += K.asm(*pre) + [K.NOP] * 8 + W_0000000300300120 + W_190281E300180118 + W_990281E3A0000119 + [K.NOP] * 12
    return w + K.out_s(5, 0) + K.out_s(6, 1) + K.out_e(3, 2) + K.out_e(4, 3) + K.out_a(6, 4) + K.out_p(9, 5)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("0e01901482600703_full", full(W_0E01901482600703, 0, PROG_P), 276),
        ("0000000fa0205828_full", full(W_0000000FA0205828, 0, PROG_P), 276),
        ("0e01901482600703_a3b", full(W_0E01901482600703 + W_0000000FA0205828, 0, PROG_P), 276),
        ("y1_e1f", loop(y1, 0x1F), 24),
        ("y1_e05", loop(y1, 0x5), 24),
        ("y1_e80", loop(y1, 0x80), 24),
        ("y2_e1f", loop(y2, 0x1F), 24),
        ("yz_e1f", loop(yz, 0x1F), 24),
        ("y1_e1f_e3", loop(y1, 0x1F, 0x2A90), 24),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, n) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one %d\n" % (i, name, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out188"))
