"""Hundred-and-ninety-third round: which word after 990281e3 a0000119 .. ends what 00000003 00300120 .. opens with p9 set.

Kit 192: with p9 set into 00000003 00300120 .., 00000003 00300120 ....990281e3 a0000119 .. (and 00000003 00300120 ....190281e3 00180118 ..) never reach the readout; through
1e000019 500d0603 .., 4036300a, 86000019 00061214 .. the frame completes, the loop running E + 1 steps.  Kit 192's frame (markers,
Y:[0x2A70 + i] = 0x1100 + i, e3 0x2A70, A6 0x480, s5 0x555, s6 0x666), p prog + p9, 284 bytes:
  s4_e20     00000003 00300120 .., 190281e3 00180118 .., 990281e3 a0000119 .., 1e000019 500d0603 ..; E 0x20.
  s5_e20     ... 1e000019 500d0603 .., 4036300a (stx A6, s6); E 0x20.
  s6_e5      ... 1e000019 500d0603 .., 4036300a, 86000019 00061214 ..; E 5.
  s6_e1      ... 1e000019 500d0603 .., 4036300a, 86000019 00061214 ..; E 1.
  s6_pad     ... 1e000019 500d0603 .., 4036300a, then 4 nops where 86000019 00061214 .. sits; E 0x20.
prog: p0..p4, p6, p8, p10, p12..p14.

    python3 -I mk193.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk187 import PROG_P, W_0000000300300120, W_190281E300180118, W_990281E3A0000119  # noqa: E402
from mk192 import W_1E000019500D0603, W_4036300A, W_8600001900061214, frame  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    p9 = PROG_P + (9,)
    s5 = (W_0000000300300120, W_190281E300180118, W_990281E3A0000119, W_1E000019500D0603, W_4036300A)
    files = (
        ("s4_e20", frame(1, 0x20, p9, s5[:4])),
        ("s5_e20", frame(2, 0x20, p9, s5)),
        ("s6_e5", frame(3, 5, p9, s5 + (W_8600001900061214,))),
        ("s6_e1", frame(4, 1, p9, s5 + (W_8600001900061214,))),
        ("s6_pad", frame(5, 0x20, p9, s5 + ([K.NOP] * 4,))),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 284\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out193"))
