"""Three-hundred-and-second round: 00e02ff8 48010004 ..'s jump p, as packet 1 reaches it.

Packet 1 reaches 00e02ff8 48010004 .. (00e02ff8 48010004 41900001 00000200; 1401: jump to q + 0x32 on a p of
p1..p4, p6, p8, p10, p12..p14, taken with all of them set) with p6 clear and p7 set.  Kit 180's
ladder (s12: 2 fall-through, 3 high landing).  Read 20 bytes.
  pkt1      packet 1's p: p1..p4, p7, p8, p10, p12..p14
  no6       packet 0's p without p6

    python3 -I mk302.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk180 import PROG_P, lad  # noqa: E402

CASES = (("pkt1", (1, 2, 3, 4, 7, 8, 10, 12, 13, 14)), ("no6", tuple(k for k in PROG_P if k != 6)))


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, ps) in enumerate(CASES, 1):
            K.write(out, name, lad(0, ps))
            f.write("%d %s one 20\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out302"))
