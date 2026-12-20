"""Two-hundred-and-twenty-third round: what 0x1765 adds, and 0xB14.

Kit 222: 0x1765 wrote R1 <- e13 + 1 whatever e5 and the old R1 (e13 0x11F -> 0x120).  But
silicon's band widths change pass by pass with e13 0x11F each pass (0xAAC reloads it), so the
"+ 1" must be something that is 1 in the frame and steps in the program; R2 .. R15 are 0 there.
0xB14's x00 (0xB0E's first slot) went back over markers +1 / +2 once with x17's p (p0, p3..p6,
p8, p10, p12..p14), not with p all 0.  Kit 216's frame.  Read 276 bytes.
  w1765_rk        0x1765, e13 0x11F, Rk 0x10 k for k 2 .. 15
  w1765_p0        0x1765, e13 0x11F, p all 0
  b14_p3 .. p14   0xB14, p0 and that one p
  b14_e0          0xB14, p all 0, e1 .. e15 0
  b14_s0          0xB14, p all 0, s1 .. s15 0

    python3 -I mk223.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402
from mk220 import W1765  # noqa: E402
from mk222 import WB14  # noqa: E402

E13 = ("lde e13, #0x11f",)


def main(out):
    os.makedirs(out, exist_ok=True)
    rk = tuple("rimm R%d, #%d" % (k, 0x10 * k) for k in range(2, 16))
    files = [
        ("w1765_rk", frame(W1765, over=E13 + rk)),
        ("w1765_p0", frame(W1765, ps=(), over=E13)),
    ]
    files += [("b14_p%d" % k, frame(WB14, ps=(k,))) for k in (3, 4, 5, 6, 8, 10, 12, 13, 14)]
    files += [
        ("b14_e0", frame(WB14, ps=(), over=tuple("lde e%d, #0" % k for k in range(1, 16)))),
        ("b14_s0", frame(WB14, ps=(), over=tuple("ldi s%d, #0" % k for k in range(1, 16)))),
    ]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out223"))
