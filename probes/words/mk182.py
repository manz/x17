"""Hundred-and-eighty-second round: 00000003 00300120 ..'s e3 / e4 rule, and which p gates its p-clearing part (1402).

Kit 181 on silicon (seeds e3 0x1030, e4 0x1040): e3 -> 0x103F, e4 -> 0x1031, s6 <- 0, p9 <- 1, no jump.
That is e3 += 0xF / e4 -= 0xF or a cross (e3 <- e4 - 1, e4 <- e3 + 1).  With p all 1 it also cleared
p1..p8 / p10..p15 and moved e1; with the program's p (p5, p7, p11, p15 clear) not.
Each file: kit 177's frame (kitlib's seeds, then the overrides below, p, the word, 12 nops, the
69-slot readout).  Read 276 bytes.
  e_prog    e3 0x2A70, e4 0x3FD (the program's), p prog
  e_far     e3 0x5000, e4 0x1234, p prog
  g5, g7, g11, g15   p prog plus that one p
prog: x17's p at 00000003 00300120 .. (p0..p4, p6, p8, p10, p12..p14).

    python3 -I mk182.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk177 import readout  # noqa: E402

WORD = [0x00000003, 0x00300120, 0x78012000, 0x9A000000, 0x00004831, 0x30324000]
PROG_P = (1, 2, 3, 4, 6, 8, 10, 12, 13, 14)
CASES = (
    ("e_prog", ("lde e3, #0x2a70", "lde e4, #0x3fd"), ()),
    ("e_far", ("lde e3, #0x5000", "lde e4, #0x1234"), ()),
    ("g5", (), (5,)),
    ("g7", (), (7,)),
    ("g11", (), (11,)),
    ("g15", (), (15,)),
)


def kit(over, extra):
    pre = [*over, *K.p_all(0), *["x18.pset p%d" % k for k in PROG_P + extra]]
    return K.seeds() + K.asm(*pre) + [K.NOP, K.NOP] + WORD + [K.NOP] * 12 + readout()


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, over, extra) in enumerate(CASES, 1):
            K.write(out, name, kit(over, extra))
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out182"))
