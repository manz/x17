"""Two-hundred-and-sixty-third round: 1d0330e3 00000018 ..'s s6 <- (s6 ? s7 : 0) threshold.

Kit 262: 1d0330e3 00000018 .. writes s6 <- s7 with s6 3 going in, 0 with s6 0x623 or 0x10003.  A select on s6
or a shift of s7 by s6 - 3 fit.  Kit 216's frame, p prog, s7 0x5175.  Read 276 bytes.
  s6_0 s6_1 s6_2 s6_3 s6_4 s6_5 s6_7 s6_8 s6_10 s6_1f s6_m1   s6 = 0, 1, .. 0x1F, -1

    python3 -I mk263.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402
from mk258 import W1D0330E300000018  # noqa: E402

VALUES = (0, 1, 2, 3, 4, 5, 7, 8, 0x10, 0x1F, -1)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, v in enumerate(VALUES, 1):
            name = "s6_m1" if v < 0 else "s6_%x" % v
            K.write(out, name, frame(W1D0330E300000018, over=("ldi s6, #%d" % v, "ldi s7, #0x5175")))
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out263"))
