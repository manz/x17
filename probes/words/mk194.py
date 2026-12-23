"""Hundred-and-ninety-fourth round: ptst 549a096d, row 001 under relation 4.

549a096d: p_dest p5, a = s1, c 4 (row 001, b = s0 by 376's 4 * c[1:0]), h[18:15] 4 (ptstRel's !=).
x17 has row 001 measured only under relation 7 (970).  The program reaches it with s1 0x64, s0 0.
Each file: kitlib's seeds, p prog (p5 clear unless noted), s1 / s0 as named, 4 nops, the word,
4 nops; slots p5, s0, s1.  12 bytes.
  a64_b0, a0_b0, a64_b64, a0_b64, an5_b0, a64_bn64    (s1, s0) = (0x64, 0), (0, 0), (0x64, 0x64),
                                                       (0, 0x64), (-5, 0), (0x64, -0x64)
  a64_b0_p5   (0x64, 0) with p5 set first
  a0_b0_p5    (0, 0) with p5 set first
prog: x17's p at 549a096d (p0..p4, p6, p8, p10, p12..p14).

    python3 -I mk194.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk187 import PROG_P, p_lines  # noqa: E402

WORD = [0x549A096D]
CASES = (("00bf580200000080_b0", 0x64, 0, False), ("a0_b0", 0, 0, False), ("00bf580200000080_b64", 0x64, 0x64, False),
         ("a0_b64", 0, 0x64, False), ("an5_b0", -5, 0, False), ("00bf580200000080_bn64", 0x64, -0x64, False),
         ("00bf580200000080_b0_p5", 0x64, 0, True), ("a0_b0_p5", 0, 0, True))


def kit(a, b, p5):
    ps = PROG_P + ((5,) if p5 else ())
    pre = [*p_lines(0, ps), "ldi s1, #%d" % a, "ldi s0, #%d" % b]
    w = K.seeds() + K.asm(*pre) + [K.NOP] * 4 + WORD + [K.NOP] * 4
    return w + K.out_p(5, 0) + K.out_s(0, 1) + K.out_s(1, 2)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, a, b, p5) in enumerate(CASES, 1):
            K.write(out, name, kit(a, b, p5))
            f.write("%d %s one 12\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out194"))
