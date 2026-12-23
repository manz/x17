"""Two-hundred-and-thirty-sixth round: 1c833543 00000140 ..'s loop body, 0xB21 and 0xB23.

With 1444 .. 1448 x17 matches silicon's 00000003 00340108 .. fingerprint and stops at d4054e10 e01c63b0 d4054e10 e01c63b0,
the first of 1c833543 00000140 ..'s two slots; the second, 0xB23 40002629, reads as dld through e1, as 40003ba9's
40003ba9 is through e13 (e13 <- Y[e13]).  Kit 225 ran the pair once: e1 <- 0x2A70, e3 <- 0; kit
226 ran 1c833543 00000140 .. with them and never ended.  If 0xB23 is e1 <- Y[e1], the loop walks a chain in Y
and ends on what Y holds, which the kit frames don't.  Kit 216's frame (markers: R1 .. R15 + 1)
unless noted; p as at 1c833543 00000140 .. (p0, p3..p6, p8, p10, p12..p14).  Read 276 bytes.
  b21_prog   d4054e10 e01c63b0 alone; e1 0x3FB, e2 0x2A70, e8 0x2A72, e9 0x3FD
  b21_alt    d4054e10 e01c63b0 alone; e1 0x100, e2 0x1234, e8 0x500, e9 0x77
  b21_r      d4054e10 e01c63b0 alone; as b21_prog with Rk = 0x10 k for k 1 .. 8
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
from mk218 import P_0000000300340108  # noqa: E402
from mk226 import frame as frame226  # noqa: E402

WD4054E10E01C63B0 = [0xD4054E10, 0xE01C63B0]
W40002629 = [0x40002629]
PROG = ("lde e1, #0x3fb", "lde e2, #0x2a70", "lde e8, #0x2a72", "lde e9, #0x3fd")
ALT = ("lde e1, #0x100", "lde e2, #0x1234", "lde e8, #0x500", "lde e9, #0x77")


def main(out):
    os.makedirs(out, exist_ok=True)
    rk = tuple("rimm R%d, #%d" % (k, 0x10 * k) for k in range(1, 9))
    files = (
        ("d4054e10e01c63b0_prog", frame216(WD4054E10E01C63B0, ps=P_0000000300340108, over=PROG)),
        ("d4054e10e01c63b0_alt", frame216(WD4054E10E01C63B0, ps=P_0000000300340108, over=ALT)),
        ("d4054e10e01c63b0_r", frame216(WD4054E10E01C63B0, ps=P_0000000300340108, over=PROG + rk)),
        ("40002629_y", frame226(W40002629, 0x3C, ("lde e1, #0x2869",))),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(files, 1):
            K.write(out, name, w)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out236"))
