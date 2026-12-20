"""Two-hundred-and-thirty-sixth round: 0xB1B's loop body, 0xB21 and 0xB23.

With 1444 .. 1448 x17 matches silicon's 0xB0E fingerprint and stops at 0xB21 (d4054e10 e01c63b0),
the first of 0xB1B's two slots; the second, 0xB23 (40002629), reads as dld through e1, as 0xAAC's
40003ba9 is through e13 (e13 <- Y[e13]).  Kit 225 ran the pair once: e1 <- 0x2A70, e3 <- 0; kit
226 ran 0xB1B with them and never ended.  If 0xB23 is e1 <- Y[e1], the loop walks a chain in Y
and ends on what Y holds, which the kit frames don't.  Kit 216's frame (markers: R1 .. R15 + 1)
unless noted; p as at 0xB1B (p0, p3..p6, p8, p10, p12..p14).  Read 276 bytes.
  b21_prog   0xB21 alone; e1 0x3FB, e2 0x2A70, e8 0x2A72, e9 0x3FD
  b21_alt    0xB21 alone; e1 0x100, e2 0x1234, e8 0x500, e9 0x77
  b21_r      0xB21 alone; as b21_prog with Rk = 0x10 k for k 1 .. 8
  b23_y      0xB23 alone in kit 226's frame (Y:0x2869 / 0x286A <- 0x3C), e1 0x2869

    python3 -I mk236.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame as frame216  # noqa: E402
from mk218 import P_B0E  # noqa: E402
from mk226 import frame as frame226  # noqa: E402

B21 = [0xD4054E10, 0xE01C63B0]
B23 = [0x40002629]
PROG = ("lde e1, #0x3fb", "lde e2, #0x2a70", "lde e8, #0x2a72", "lde e9, #0x3fd")
ALT = ("lde e1, #0x100", "lde e2, #0x1234", "lde e8, #0x500", "lde e9, #0x77")


def main(out):
    os.makedirs(out, exist_ok=True)
    rk = tuple("rimm R%d, #%d" % (k, 0x10 * k) for k in range(1, 9))
    files = (
        ("b21_prog", frame216(B21, ps=P_B0E, over=PROG)),
        ("b21_alt", frame216(B21, ps=P_B0E, over=ALT)),
        ("b21_r", frame216(B21, ps=P_B0E, over=PROG + rk)),
        ("b23_y", frame226(B23, 0x3C, ("lde e1, #0x2869",))),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(files, 1):
            K.write(out, name, w)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out236"))
