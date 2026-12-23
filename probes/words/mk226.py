"""Two-hundred-and-twenty-sixth round: a0142e10 40140274 / 18176ef0 41860000's e3 / e12, and 1c833543 00000140 .. with its own slots.

Kit 220's w1769 (e7 0x2869, Y 3, e3 0x480, e12 0) left e12 0xFFFF; silicon's band values fit e12
= e3 - 0x481 with e3 = 0x480 + the band's end.  Nothing else on the pass writes e3 or steps e12 by
a width (kits 224 / 225).  Kit 220's frame (Y:0x2869 / 0x286A <- y, R1 .. R15 0, the state, p
prog; the words; e11 <- e12; markers; readout).  And 1c833543 00000140 .. loops on itself (1437) over d4054e10 e01c63b0 /
0xB23, but kit 225 had that pair write e1 <- e2 (and e3 <- 0): b1b_loop runs the three as laid
out in the program with e1 3.  A timeout there is a loop that never ends.  Read 276 bytes.
  w1769_480   18176ef0 41860000, e7 0x2869, y 3, e3 0x480, e12 0x123
  w1769_500   the same, e3 0x500
  w1769_y10   the same as w1769_480, y 0x10
  w1767_480   a0142e10 40140274, R1 0x11F, e3 0x480, e12 0x123
  w1767_500   the same, e3 0x500
  b1b_loop    1c833543 00000140 .., 0xB21, 0xB23; e1 3, e2 0x2A70, e8 0x2A72, e9 0x3FD, p as at 1c833543 00000140 ..

    python3 -I mk226.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk180  # noqa: E402
from mk175 import jmp17  # noqa: E402
from mk177 import readout  # noqa: E402
from mk212 import PROG_P  # noqa: E402
from mk214 import OUT, inc  # noqa: E402
from mk216 import frame as frame216  # noqa: E402
from mk218 import P_0000000300340108  # noqa: E402
from mk220 import E11_E12, WA0142E1040140274, W18176EF041860000, Y_TABLE  # noqa: E402
from mk224 import W1C83354300000140  # noqa: E402
from mk225 import WD4054E10E01C63B0  # noqa: E402


def frame(words, y, over):
    w = K.seeds() + K.asm("ldi s11, #%d" % y) + [K.NOP]
    w += K.store(11, Y_TABLE) + [K.NOP] + K.store(11, Y_TABLE + 1) + [K.NOP]
    pre = ["rimm R%d, #0" % k for k in range(1, 16)] + list(over) + [*mk180.p_lines(0, PROG_P)]
    w += K.asm(*pre) + [K.NOP, K.NOP] + words + [E11_E12] + [inc(k) for k in range(1, 16)]
    w += jmp17(OUT - len(w))
    assert len(w) <= OUT
    return w + [K.NOP] * (OUT - len(w)) + readout()


def main(out):
    os.makedirs(out, exist_ok=True)
    s1769 = ("lde e7, #0x2869", "lde e12, #0x123")
    s1767 = ("rimm R1, #0x11f", "lde e12, #0x123")
    loop = ("lde e1, #3", "lde e2, #0x2a70", "lde e8, #0x2a72", "lde e9, #0x3fd")
    files = (
        ("w18176ef041860000_480", frame(W18176EF041860000, 3, s1769 + ("lde e3, #0x480",))),
        ("w18176ef041860000_500", frame(W18176EF041860000, 3, s1769 + ("lde e3, #0x500",))),
        ("w18176ef041860000_y10", frame(W18176EF041860000, 0x10, s1769 + ("lde e3, #0x480",))),
        ("wa0142e1040140274_480", frame(WA0142E1040140274, 3, s1767 + ("lde e3, #0x480",))),
        ("wa0142e1040140274_500", frame(WA0142E1040140274, 3, s1767 + ("lde e3, #0x500",))),
        ("1c83354300000140_loop", frame216(W1C83354300000140 + WD4054E10E01C63B0, ps=P_0000000300340108, over=loop)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(files, 1):
            K.write(out, name, w)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out226"))
