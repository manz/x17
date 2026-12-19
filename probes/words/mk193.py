"""Hundred-and-ninety-third round: which word after 0xA22 ends what 0xA16 opens with p9 set.

Kit 192: with p9 set into 0xA16, 0xA16..0xA22 (and 0xA16..0xA1C) never reach the readout; through
0xA28, 0xA2C, 0xA2D the frame completes, the loop running E + 1 steps.  Kit 192's frame (markers,
Y:[0x2A70 + i] = 0x1100 + i, e3 0x2A70, A6 0x480, s5 0x555, s6 0x666), p prog + p9, 284 bytes:
  s4_e20     0xA16, 0xA1C, 0xA22, 0xA28; E 0x20.
  s5_e20     ... 0xA28, 0xA2C (stx A6, s6); E 0x20.
  s6_e5      ... 0xA28, 0xA2C, 0xA2D; E 5.
  s6_e1      ... 0xA28, 0xA2C, 0xA2D; E 1.
  s6_pad     ... 0xA28, 0xA2C, then 4 nops where 0xA2D sits; E 0x20.
prog: p0..p4, p6, p8, p10, p12..p14.

    python3 -I mk193.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk187 import PROG_P, W_A16, W_A1C, W_A22  # noqa: E402
from mk192 import W_A28, W_A2C, W_A2D, frame  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    p9 = PROG_P + (9,)
    s5 = (W_A16, W_A1C, W_A22, W_A28, W_A2C)
    files = (
        ("s4_e20", frame(1, 0x20, p9, s5[:4])),
        ("s5_e20", frame(2, 0x20, p9, s5)),
        ("s6_e5", frame(3, 5, p9, s5 + (W_A2D,))),
        ("s6_e1", frame(4, 1, p9, s5 + (W_A2D,))),
        ("s6_pad", frame(5, 0x20, p9, s5 + ([K.NOP] * 4,))),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 284\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out193"))
