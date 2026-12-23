"""Two-hundred-and-eighty-sixth round: 005001c3 00480008 .. .. 0xB7A verbatim (who uses 18c5daf7 c00e0000 ..'s field?).

Silicon never runs 0xB71 or 0xB74, yet 18c5daf7 c00e0000 ..'s [20:5] (0x2ED7) lands in e4 before 0d0999cb, and
005001c3 00480008 .. jumps +0x12 (to 0d0999cb) in every frame.  Here the program's words 005001c3 00480008 .. .. 0xB7A sit at
their offsets (18 syllables), so 005001c3 00480008 .. lands on the first marker (R1).  Y:0x2EC4 0, 0x2ED6
0x1234, 0x2ED7 0x2345; e1 0x2EC4; kit 216's frame, OUT 0x140, p as the program's.  Read 276
bytes.
  full        verbatim
  mk72        18c5daf7 c00e0000 ..'s head 18c5da17 ([20:5] 0x2ED0)
  nop72       0xB72 / 0xB73 <- two nops (40000005)
  nop71       42e40227 <- nop

    python3 -I mk286.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk284 import planted  # noqa: E402
from mk285 import E1, PP  # noqa: E402

PROG = [0x005001C3, 0x00480008, 0x18006000, 0x08000000, 0x00000000, 0x0020C010,  # 005001c3 00480008 ..
        0x5005DAC6, 0x4180028A, 0x42E40227,  # 5005dac6 .. 42e40227
        0x18C5DAF7, 0xC00E0000,  # 18c5daf7 c00e0000 ..
        0x8360040A, 0x00C5D899, 0x02142000, 0x25010016, 0x09C63001,  # 0xB74 .. 0xB78
        0x1C000015, 0x26C383A0]  # 1c000015 26c383a0
NOP = 0x40000005


def with_(i, *ws):
    w = list(PROG)
    w[i:i + len(ws)] = ws
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    assert len(PROG) == 0x12
    files = (
        ("full", planted(0, PROG, PP, E1)),
        ("mk72", planted(0, with_(9, 0x18C5DA17), PP, E1)),
        ("nop72", planted(0, with_(9, NOP, NOP), PP, E1)),
        ("nop71", planted(0, with_(8, NOP), PP, E1)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out286"))
