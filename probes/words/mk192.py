"""Hundred-and-ninety-second round: 0xA16 entered with p9 set, as in the program, with what follows it.

Kit 191: 0xA16 alone with p9 set never reaches the readout (e4 0 / 1 / 0x20, and the ladder); with p9
cleared it completes.  Silicon's program enters 0xA16 with exactly p prog + p9 and reaches 0xA2D,
so the words after 0xA16 may matter (a repeat over 0xA16..0xA22, or a jump into them).
kit 191's frame: slots 0..68 zeroed, started 0x5A00 + n at slot pair 69, done 0xD000 + n at 70.
Every file: e3 0x2A70, e4 E, A6 0x480, s5 0x555, s6 0x666, Y:[0x2A70 + i] = 0x1100 + i (i < 0x40),
p prog + p9 (pset) unless noted; the words, 12 nops, kit 177's 69-slot readout.  284 bytes.
  s3_e20     0xA16, 0xA1C, 0xA22; E 0x20.
  s3_e5      0xA16, 0xA1C, 0xA22; E 5.
  s2_e20     0xA16, 0xA1C; E 0x20 (no 0xA22).
  s6_e20     0xA16, 0xA1C, 0xA22, 0xA28, 0xA2C (stx A6, s6), 0xA2D, as in the image; E 0x20.
  s3_clr     0xA16, 0xA1C, 0xA22; E 0x20, p prog with p9 clear (kit 188's case, in this frame).
prog: p0..p4, p6, p8, p10, p12..p14.

    python3 -I mk192.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk177 import readout  # noqa: E402
from mk187 import PROG_P, W_A16, W_A1C, W_A22, p_lines  # noqa: E402
from mk191 import half, mark  # noqa: E402

W_A28 = [0x1E000019, 0x500D0603, 0x00CC0000, 0x00030030]
W_A2C = [0x4036300A]
W_A2D = [0x86000019, 0x00061214, 0x09E42000, 0x21D38000]


def frame(n, e4, ps, words):
    w = K.seeds()
    for k in range(69):
        w += half(K.YOUT + 2 * k, 0) + half(K.YOUT + 2 * k + 1, 0)
    w += mark(70, 0)
    for i in range(0x40):
        w += half(0x2A70 + i, 0x1100 + i)
    w += mark(69, 0x5A00 + n)
    pre = ["lda A6, #0x480", "lde e3, #0x2a70", "lde e4, #%#x" % e4, "ldi s5, #0x555", "ldi s6, #0x666",
           *p_lines(0, ps)]
    w += K.asm(*pre) + [K.NOP] * 8
    for word in words:
        w += word
    return w + [K.NOP] * 12 + readout() + mark(70, 0xD000 + n)


def main(out):
    os.makedirs(out, exist_ok=True)
    p9 = PROG_P + (9,)
    s3 = (W_A16, W_A1C, W_A22)
    files = (
        ("s3_e20", frame(1, 0x20, p9, s3)),
        ("s3_e5", frame(2, 5, p9, s3)),
        ("s2_e20", frame(3, 0x20, p9, (W_A16, W_A1C))),
        ("s6_e20", frame(4, 0x20, p9, s3 + (W_A28, W_A2C, W_A2D))),
        ("s3_clr", frame(5, 0x20, PROG_P, s3)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 284\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out192"))
