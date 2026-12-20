"""Two-hundred-and-ninetieth round: is 0xB69's jump ignored right after a taken jump?

Silicon runs 0xB6F -> 0xB70 -> 0xB71 -> 0xB72 .. straight (MARK e11 at 0xB71 seen at 0xB80) and
0xB69's +0x12 jump is irrelevant there, though every frame took it.  In the program 0xB69 is the
second bundle after 0xB5B's taken jump lands (0xB67, 0xB69); in the frames nothing jumped before
it.  Here 0xB45's jump (5040018b: +0xC on p4 clear, two slots) lands on 0xB67's word and then
0xB69 .. 0xB7A verbatim; the control falls into the same words.  Y planted (0x2EC4 0, 0x2ED6
0x1234, 0x2ED7 0x2345), e1 0x2EC4, program p (p4 clear), kit 216's frame, OUT 0x140.  Read 276
bytes.
  jmp_b67     jump -> 0xB67, 0xB69 ..
  jmp_b69     jump -> 0xB69 .. (0xB67 not run)
  fall_b67    no jump: 0xB67, 0xB69 .. (0xB45's slot is a nop)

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
B67 = [0x9C05D895, 0x660003C0]


def jumped(tail):
    return [JMP] + [NOP] * 11 + tail


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("jmp_b67", planted(0, jumped(B67 + PROG), PP, E1)),
        ("jmp_b69", planted(0, jumped(PROG), PP, E1)),
        ("fall_b67", planted(0, [NOP] * 12 + B67 + PROG, PP, E1)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out290"))
