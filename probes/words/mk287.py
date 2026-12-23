"""Two-hundred-and-eighty-seventh round: kit 286 with 005001c3 00480008 .. at the program's fetch alignment.

Kit 286's verbatim 005001c3 00480008 .. .. 0xB7A gave e4 0x2ED6 in a frame, where silicon's program gets 18c5daf7 c00e0000 ..'s
0x2ED7.  The program's 005001c3 00480008 .. sits at q = 1 mod 8 (an 8-syllable fetch line: a run of words holds
the second slot and 18c5daf7 c00e0000 ..); the frames had it at 5 mod 8.  Here nops in front put it at 1 mod 8
(checked on the built file).  As kit 286 otherwise.  Read 276 bytes.
  full_a      verbatim
  mk72_a      18c5daf7 c00e0000 ..'s head 18c5da17 ([20:5] 0x2ED0)
  nop72_a     0xB72 / 0xB73 <- nops
  lay_a       kit 275's lay (005001c3 00480008 .., 5005dac6, 4180028a only; markers from 42e40227's offset)

    python3 -I mk287.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk284 import LAY, planted  # noqa: E402
from mk285 import E1, PP  # noqa: E402
from mk286 import NOP, PROG, with_  # noqa: E402


def aligned(words):
    for pad in range(8):
        w = planted(0, [NOP] * pad + words, PP, E1)
        q = w.index(PROG[0], 0)
        if q % 8 == 1:
            return w
    raise AssertionError("no alignment")


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("full_a", aligned(PROG)),
        ("mk72_a", aligned(with_(9, 0x18C5DA17))),
        ("nop72_a", aligned(with_(9, NOP, NOP))),
        ("lay_a", aligned(LAY)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out287"))
