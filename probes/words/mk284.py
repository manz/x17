"""Two-hundred-and-eighty-fourth round: 5005dac6 with R set, and 005001c3 00480008 ..'s p3 with p3 clear.

Silicon leaves 005001c3 00480008 .. to 4c7f41cb with e4 0x2ED7 on both passes; the kits so far gave 0x2ED6 with
R zeroed for 5005dac6 (5005dac6, x17: lde e4, #0x2ED6).  And silicon has p3 0 at 4405d866 on pass 2
with 9c05d895 660003c0's p3 1: something on 005001c3 00480008 ..'s route clears it, which a kit with p3 set going in
might not have shown.  Y planted as kit 275 (0x2EC4 per file, 0x2ED6 0x1234, 0x2ED7 0x2345).
Kit 216's frame (OUT 0x140).  Read 276 bytes.
  b6f_r       5005dac6 alone, p prog, R_k = 0x10k
  lay_p3_0    kit 275's lay, p prog without p3, Y:0x2EC4 0
  lay_p3_1    the same, Y:0x2EC4 1
  lay_r       kit 275's lay, p prog, Y:0x2EC4 0, R_k = 0x10k (k != 6)

    python3 -I mk284.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk216  # noqa: E402
import mk275  # noqa: E402
from mk212 import PROG_P  # noqa: E402
from mk282 import RS  # noqa: E402

LAY = mk275.W005001C300480008 + mk275.W5005DAC6 + mk275.W4180028A
NO3 = tuple(k for k in PROG_P if k != 3)


def planted(y, words, ps, over):
    mk275.PLANT = ((0x2EC4, y), (0x2ED6, 0x1234), (0x2ED7, 0x2345))
    frame = mk216.frame
    mk216.frame = lambda w, over=(): frame(w, ps=ps, over=over)
    mk275.frame = mk216.frame
    try:
        return mk275.planted(words, over)
    finally:
        mk216.frame = mk275.frame = frame


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("5005dac6_r", planted(0, mk275.W5005DAC6, PROG_P, RS)),
        ("lay_p3_0", planted(0, LAY, NO3, ("lde e1, #0x2ec4",))),
        ("lay_p3_1", planted(1, LAY, NO3, ("lde e1, #0x2ec4",))),
        ("lay_r", planted(0, LAY, PROG_P, ("lde e1, #0x2ec4",) + RS)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out284"))
