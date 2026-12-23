"""Two-hundred-and-thirty-third round: what 1142a817 b20ce19c .. reads in sequence.

1142a817 b20ce19c .. adds 3 to e12 after 84a00013 23ac6102 .. 00000019 00040000 .. (kits 228, 231, even with nops between) but 1 alone
(kits 224 .. 232, whatever A1 / A5 / R1 / R3 / s3 / s11 / e7 / e10 / e12).  With 1444 / 1445 x17
matches silicon's e3 / R2 / R11 at every pass; e12 is short by width - 2 a pass (0x3A1 against
0x3FF at 00000003 00340108 ..), so in the program 1142a817 b20ce19c .. adds width - 1.  Here kit 228's frame runs 84a00013 23ac6102 ..
00000019 00040000 .., then overwrites one group with the frame's seed values, then 1142a817 b20ce19c .., then e11 <- e12.
Registers the 69 slots never showed (e12 .. e15) and e1 are the likeliest.  Read 276 bytes.
  base       no overwrite (expect e12 3)
  o_e13      e13 <- 0x10D0
  o_e14      e14 <- 0x10E0
  o_e15      e15 <- 0x10F0
  o_e1       e1 <- 0x1010
  o_r        R1 .. R15 <- 0
  o_e4_9     e4 .. e9 <- seeds (e7 kept 4)

    python3 -I mk233.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk212 import W026003F74283CA00  # noqa: E402
from mk215 import WORDS  # noqa: E402
from mk220 import SEQ  # noqa: E402
from mk228 import frame as frame228  # noqa: E402

W = dict(WORDS)


def main(out):
    os.makedirs(out, exist_ok=True)
    to_1773 = SEQ + W026003F74283CA00 + W["w0000001900040000"]
    groups = (
        ("base", ()),
        ("o_e13", ("lde e13, #0x10d0",)),
        ("o_e14", ("lde e14, #0x10e0",)),
        ("o_e15", ("lde e15, #0x10f0",)),
        ("o_e1", ("lde e1, #0x1010",)),
        ("o_r", tuple("rimm R%d, #0" % k for k in range(1, 16))),
        ("o_e4_9", tuple("lde e%d, #%d" % (k, 0x1000 + 0x10 * k) for k in (4, 5, 6, 8, 9))),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, over) in enumerate(groups, 1):
            mid = (K.asm(*over) if over else []) + [K.NOP, K.NOP]
            K.write(out, name, frame228(to_1773 + mid + W["w1142a817b20ce19c"]))
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out233"))
