"""Two-hundred-and-seventy-eighth round: who clears A6 (and A5) between 0x5B9 and 0x64E?

Silicon's A6 is 0x880 at 0x5B9 (arrival 2) and 0 at 0x64E; A5 0x87F -> 0.  x17 clears A5 at
0x5ED (aba00017 0310a812 26000104) and never A6.  The words of 0x5E8 .. 0x5F5 that x17 reads
without an A6 write, each alone in kit 216's frame (A_k seeded 0x200 + 0x10k), p prog.  Read 276
bytes.
  w5e8      1400000f a0002000 (x17: no effect)
  w5ea      00200017 50010003 a0000044
  w5ed      aba00017 0310a812 26000104
  w5f4      808c0c2c (0x5F2's slot)
  w5f5      00600010 6044d030 (0x5F2's slot)

    python3 -I mk278.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402

WORDS = (
    ("w5e8", [0x1400000F, 0xA0002000]),
    ("w5ea", [0x00200017, 0x50010003, 0xA0000044]),
    ("w5ed", [0xABA00017, 0x0310A812, 0x26000104]),
    ("w5f4", [0x808C0C2C]),
    ("w5f5", [0x00600010, 0x6044D030]),
)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(WORDS, 1):
            K.write(out, name, frame(w))
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out278"))
