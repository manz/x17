"""Two-hundred-and-ninetieth round: is 005001c3 00480008 ..'s jump ignored right after a taken jump?

Silicon runs 0xB6F -> 0xB70 -> 0xB71 -> 0xB72 .. straight (MARK e11 at 42e40227 seen at 4405d866) and
005001c3 00480008 ..'s +0x12 jump is irrelevant there, though every frame took it.  In the program 005001c3 00480008 .. is the
second bundle after 4de0018b's taken jump lands (9c05d895 660003c0, 005001c3 00480008 ..); in the frames nothing jumped before
it.  Here 5040018b's jump (5040018b: +0xC on p4 clear, two slots) lands on 9c05d895 660003c0's word and then
005001c3 00480008 .. .. 0xB7A verbatim; the control falls into the same words.  Y planted (0x2EC4 0, 0x2ED6
0x1234, 0x2ED7 0x2345), e1 0x2EC4, program p (p4 clear), kit 216's frame, OUT 0x140.  Read 276
bytes.
  jmp_b67     jump -> 0xB67, 005001c3 00480008 .. ..
  jmp_b69     jump -> 0xB69 .. (9c05d895 660003c0 not run)
  fall_b67    no jump: 9c05d895 660003c0, 005001c3 00480008 .. .. (5040018b's slot is a nop)

    python3 -I mk290.py [OUTDIR]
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

JMP = 0x5040018B
W9C05D895660003C0 = [0x9C05D895, 0x660003C0]


def jumped(tail):
    return [JMP] + [NOP] * 11 + tail


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("jmp_b67", planted(0, jumped(W9C05D895660003C0 + PROG), PP, E1)),
        ("jmp_b69", planted(0, jumped(PROG), PP, E1)),
        ("fall_b67", planted(0, [NOP] * 12 + W9C05D895660003C0 + PROG, PP, E1)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out290"))
