"""Three-hundred-and-forty-ninth round: 80e4ceac's pcond (80e4ceac) on R2 and A12.

Kit 348: 80e4ceac writes p7 only and sets it on seed registers.  Silicon's program reached it with
A12 1 and left p7 clear (1c0eb808 fell through to 00027853 26026900); x17's A12 0 there set p7.  The listing
reads it as pcond p7, R2, A12, #0x1d.
  c_R_A     zero seeds, R2 = R, A12 = A, p all 0, then the word.  Out p7 (slot 0).  Read 4 bytes.
Wipe first.

    python3 -I mk349.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk330 import zero_seeds  # noqa: E402

WORD = [0x80E4CEAC]
R2S = (0, 1, 2, 0x1D, 0x1E, 0x480)
A12S = (0, 1, 2, 0x1D, 0x1E, 0x480)


def kit(r2, a12):
    w = zero_seeds() + K.asm(*K.p_all(0), "rimm R2, #%#x" % r2, "lda A12, #%#x" % a12) + [K.NOP] * 3
    return w + WORD + [K.NOP] * 3 + K.out_p(7, 0) + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for r2 in R2S:
            for a12 in A12S:
                i += 1
                name = "c_%x_%x" % (r2, a12)
                K.write(out, name, kit(r2, a12))
                f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out349"))
