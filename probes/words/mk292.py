"""Two-hundred-and-ninety-second round: 9c05d895 660003c0's p3 with the program's p, alone and before a jump.

Kit 291: 9c05d895 660003c0 then 5040018b's jump read p3 clear (program p: p3 1, p4 0), the jump alone p3 set;
1464 (kit 274's p3_only, other p clear) has p3 <- !(p3 & p4) = 1.  Program p, Y planted, e1
0x2EC4, kit 216's frame, OUT 0x140.  Read 276 bytes.
  b67_pp      9c05d895 660003c0 alone
  b67_nop_j   9c05d895 660003c0, a nop, 5040018b's jump
  b67_lay     9c05d895 660003c0, then kit 275's lay (005001c3 00480008 .., 5005dac6, 4180028a; markers at 42e40227's offset)
  b67_p3      9c05d895 660003c0 alone, p3 only (kit 274's p3_only again, as control)

    python3 -I mk292.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk284 import LAY, planted  # noqa: E402
from mk285 import E1, PP  # noqa: E402
from mk286 import NOP  # noqa: E402
from mk290 import W9C05D895660003C0, JMP  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("9c05d895660003c0_pp", planted(0, W9C05D895660003C0, PP, E1)),
        ("9c05d895660003c0_nop_j", planted(0, W9C05D895660003C0 + [NOP, JMP], PP, E1)),
        ("9c05d895660003c0_lay", planted(0, W9C05D895660003C0 + LAY, PP, E1)),
        ("9c05d895660003c0_p3", planted(0, W9C05D895660003C0, (3,), E1)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out292"))
