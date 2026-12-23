"""Two-hundred-and-eighty-ninth round: 0xB6C .. 0xB7A entered at 0xB6C.

Moving 005001c3 00480008 ..'s jump to +0x13 changed nothing on silicon (kit 288 confirmed the field), so its
+0x12 jump is not silicon's route to 0d0999cb, yet 5005dac6 / 4180028a / 18c5daf7 c00e0000 .. run and 0xB71 / 0xB74 do
not.  If silicon enters 005001c3 00480008 ..'s second half as a bundle of its own (08000000 00000000 0020c010)
with a jump to 18c5daf7 c00e0000 .. after 5005dac6 / 4180028a, a frame starting there shows it: e4 0x2ED7 (18c5daf7 c00e0000 ..) and
the markers after 0xB7A.  Y:0x2EC4 0, 0x2ED6 0x1234, 0x2ED7 0x2345, e1 0x2EC4, program p, kit 216's
frame, OUT 0x140.  Read 276 bytes.
  from_b6c    0xB6C .. 0xB7A verbatim
  from_b6d    0xB6D .. 0xB7A
  from_b6e    0xB6E .. 0xB7A

    python3 -I mk289.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk284 import planted  # noqa: E402
from mk285 import E1, PP  # noqa: E402
from mk286 import PROG  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    files = tuple(("from_b6%s" % c, planted(0, PROG[k:], PP, E1)) for c, k in (("c", 3), ("d", 4), ("e", 5)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out289"))
