"""Two-hundred-and-nineteenth round: 0xB0E's predicate, and 0x176E's e12.

Kit 218: 0xB0E jumped (two slots, landing at +8) with x17's p (p0, p3..p6, p8, p10, p12..p14)
and with every p set, not with p all 0 (which set p4 itself).  Here one p each beside p0.  And
silicon left the 0xAA3 loop with e12 0x3FF and e10 0x2A70 + 0x3FF, where x17's 0x176E writes
e12 <- 0x2A70: the 69 slots don't hold e12, so w176e_e12 copies it into e11 (rop e11 <- e12,
40201787) after the word.  Kit 216's frame.  A timeout is a jump out of the frame.
Read 276 bytes.
  b0e_p3 .. b0e_p14   0xB0E, p0 and that one p
  w176e_e12           0x176E 40054e0f a25e0961, p prog, then e11 <- e12
  w176e_e12_r1        the same, R1 0x55 first

    python3 -I mk219.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk212 import PROG_P, W176E  # noqa: E402
from mk216 import frame  # noqa: E402
from mk218 import WB0E  # noqa: E402

E11_E12 = 0x40201787


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("b0e_p%d" % k, frame(WB0E, ps=(k,))) for k in (3, 5, 6, 8, 10, 12, 13, 14)]
    files += [
        ("w176e_e12", frame(W176E + [E11_E12], ps=PROG_P)),
        ("w176e_e12_r1", frame(W176E + [E11_E12], ps=PROG_P, over=("rimm R1, #0x55",))),
    ]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out219"))
