"""Two-hundred-and-ninety-first round: what does 0xB67 do to the jump after it?

Kit 290: 0xB67 (9c05d895 660003c0) right before 0xB69 makes 0xB69's +0x12 jump vanish (0xB6F ..
0xB7A run straight, e4 0x2ED7), however 0xB67 is reached; without 0xB67 the jump is taken.
Program p (p4 clear), Y planted (0x2EC4 0, 0x2ED6 0x1234, 0x2ED7 0x2345), e1 0x2EC4, kit 216's
frame, OUT 0x140.  Read 276 bytes.
  b67_j45      0xB67, then 0xB45's 5040018b (+0xC on p4 clear, 2 slots), then markers
  b67_nop_b69  0xB67, a nop, then 0xB69 .. 0xB7A (does it reach one bundle further?)
  b67_b69x2    0xB67, 0xB69 .. 0xB7A, then 0xB69 .. 0xB7A again (only the first 0xB69 shadowed?)
  j45          control: 5040018b then markers, no 0xB67

    python3 -I mk291.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk284 import planted  # noqa: E402
from mk285 import E1, PP  # noqa: E402
from mk286 import NOP, PROG  # noqa: E402
from mk290 import B67, JMP  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("b67_j45", planted(0, B67 + [JMP], PP, E1)),
        ("b67_nop_b69", planted(0, B67 + [NOP] + PROG, PP, E1)),
        ("b67_b69x2", planted(0, B67 + PROG + PROG, PP, E1)),
        ("j45", planted(0, [JMP], PP, E1)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out291"))
