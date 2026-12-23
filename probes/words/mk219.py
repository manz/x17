"""Two-hundred-and-nineteenth round: 00000003 00340108 ..'s predicate, and 40054e0f a25e0961's e12.

Kit 218: 00000003 00340108 .. jumped (two slots, landing at +8) with x17's p (p0, p3..p6, p8, p10, p12..p14)
and with every p set, not with p all 0 (which set p4 itself).  Here one p each beside p0.  And
silicon left the 406cc0a7 loop with e12 0x3FF and e10 0x2A70 + 0x3FF, where x17's 40054e0f a25e0961 writes
e12 <- 0x2A70: the 69 slots don't hold e12, so w176e_e12 copies it into e11 (rop e11 <- e12,
40201787) after the word.  Kit 216's frame.  A timeout is a jump out of the frame.
Read 276 bytes.
  b0e_p3 .. b0e_p14   00000003 00340108 .., p0 and that one p
  w176e_e12           40054e0f a25e0961 40054e0f a25e0961, p prog, then e11 <- e12
  w176e_e12_r1        the same, R1 0x55 first

    python3 -I mk219.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk212 import PROG_P, W40054E0FA25E0961  # noqa: E402
from mk216 import frame  # noqa: E402
from mk218 import W0000000300340108  # noqa: E402

E11_E12 = 0x40201787


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("0000000300340108_p%d" % k, frame(W0000000300340108, ps=(k,))) for k in (3, 5, 6, 8, 10, 12, 13, 14)]
    files += [
        ("w40054e0fa25e0961_e12", frame(W40054E0FA25E0961 + [E11_E12], ps=PROG_P)),
        ("w40054e0fa25e0961_e12_r1", frame(W40054E0FA25E0961 + [E11_E12], ps=PROG_P, over=("rimm R1, #0x55",))),
    ]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out219"))
