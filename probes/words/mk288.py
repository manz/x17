"""Two-hundred-and-eighty-eighth round: does 0xB6A <- 004c0008 move 005001c3 00480008 ..'s landing to +0x13?

The program MARK 0xB6A 00480008 -> 004c0008 (read as 005001c3 00480008 ..'s offset field, 1434's
{w2[0], w1[31:18]}) changed nothing on silicon.  Kit 275's lay with that syllable, and the
original as control.  Y:0x2EC4 0, e1 0x2EC4, p as the program's, kit 216's frame, OUT 0x140.
Read 276 bytes.
  lay_13      005001c3 00480008 .. with 004c0008 (expect R1 .. R11 skipped)
  lay_12      the original (R1 .. R10 skipped)

    python3 -I mk288.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk284 import LAY, planted  # noqa: E402
from mk285 import E1, PP  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    lay13 = list(LAY)
    assert lay13[1] == 0x00480008
    lay13[1] = 0x004C0008
    files = (("lay_13", planted(0, lay13, PP, E1)), ("lay_12", planted(0, LAY, PP, E1)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out288"))
