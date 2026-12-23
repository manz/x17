"""Three-hundred-and-first round: 00000003 06000000 ..'s jump p, as packet 1 reaches it.

x17 now finishes packet 0 (two band passes, counter at Y:0x2EC4) and stops in packet 1 at 00000003 06000000 ..'s
x03, whose jump to q + 0x180 (1400) is taken with p all clear and not with packet 0's p (p1..p4,
p6, p8..p10, p12..p14); packet 1 brings p6 clear and p7 set.  Kit 179's ladder (s12: 2 fall-through,
3 high landing, s9 the distance).  Read 20 bytes.
  pkt1      packet 1's p: p1..p4, p7..p10, p12..p14
  no6       packet 0's p without p6
  with7     packet 0's p plus p7

    python3 -I mk301.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk179 import PROG_P, kit  # noqa: E402

CASES = (
    ("pkt1", (1, 2, 3, 4, 7, 8, 9, 10, 12, 13, 14)),
    ("no6", tuple(k for k in PROG_P if k != 6)),
    ("with7", tuple(sorted(PROG_P + (7,)))),
)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, ps) in enumerate(CASES, 1):
            K.write(out, name, kit(0, ps))
            f.write("%d %s one 20\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out301"))
