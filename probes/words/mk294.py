"""Two-hundred-and-ninety-fourth round: a run of words, one bundle at a time.

With 9c05d895 660003c0's p3 <- !p8 (1464) and 005001c3 00480008 ..'s jump on p3 (1469) x17 now falls through 005001c3 00480008 .. like
silicon and stops at 18c5daf7 c00e0000 ..'s 18c5daf7 c00e0000 8360040a.  x17's state at 18c5daf7 c00e0000 ..: e1 1, e2 0x2A70,
e3 0x1F, e4 0x2ED6, e5 0xFFFF, e6 0x31, e7 0x60, e8 9, e9 0x3FD, R1 0x880, R2 0x60, R3 0x31, R6 1,
R7 1, R10 1, R11 1, R12 1, s3 0x1F, s4 4, s8 1, the program's p.  Y planted: 0x2EC4 0, 0x2ED6 1,
0x2ED7 0x2345, 0x2EC5 0x55.  Kit 216's frame, OUT 0x140.  Read 276 bytes.
  w71     42e40227 (x17: rop s0, R11, e1, R0, #2 -> e1, R11 <- 1 there)
  w72     18c5daf7 c00e0000 8360040a
  w75     00c5d899 02142000 25010016 09c63001
  w79     1c000015 26c383a0
  w72_79  18c5daf7 c00e0000 .. .. 0xB7A together

    python3 -I mk294.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk275  # noqa: E402
import mk216  # noqa: E402
from mk285 import PP  # noqa: E402

W71 = [0x42E40227]
W72 = [0x18C5DAF7, 0xC00E0000, 0x8360040A]
W75 = [0x00C5D899, 0x02142000, 0x25010016, 0x09C63001]
W79 = [0x1C000015, 0x26C383A0]
ST = ("lde e1, #1", "lde e2, #0x2a70", "lde e3, #0x1f", "lde e4, #0x2ed6", "lde e5, #-1", "lde e6, #0x31",
      "lde e7, #0x60", "lde e8, #9", "lde e9, #0x3fd", "rimm R1, #0x880", "rimm R2, #0x60", "rimm R3, #0x31",
      "rimm R6, #1", "rimm R7, #1", "rimm R10, #1", "rimm R11, #1", "rimm R12, #1", "ldi s3, #0x1f",
      "ldi s4, #4", "ldi s8, #1")


PLANT = ((0x2EC4, 0), (0x2ED6, 1), (0x2ED7, 0x2345), (0x2EC5, 0x55))


def planted(words):
    mk275.PLANT = PLANT
    frame = mk216.frame
    mk275.frame = lambda w, over=(): frame(w, ps=PP, over=over)
    try:
        return mk275.planted(words, ST)
    finally:
        mk275.frame = frame


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [(name, planted(w)) for name, w in (("w71", W71), ("w72", W72), ("w75", W75), ("w79", W79),
                                                  ("w72_79", W72 + W75 + W79))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out294"))
