"""Two-hundred-and-seventy-eighth round: who clears A6 (and A5) between 9c000016 00150000 .. and 80485fac?

Silicon's A6 is 0x880 at 9c000016 00150000 .. (arrival 2) and 0 at 80485fac; A5 0x87F -> 0.  x17 clears A5 at
aba00017 0310a812 26000104 and never A6.  The words of 1400000f a0002000 .. 00600010 6044d030 that x17 reads
without an A6 write, each alone in kit 216's frame (A_k seeded 0x200 + 0x10k), p prog.  Read 276
bytes.
  w5e8      1400000f a0002000 (x17: no effect)
  w5ea      00200017 50010003 a0000044
  w5ed      aba00017 0310a812 26000104
  w5f4      808c0c2c (0a0001d0 80a20017's slot)
  w5f5      00600010 6044d030 (0a0001d0 80a20017's slot)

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
    ("w1400000fa0002000", [0x1400000F, 0xA0002000]),
    ("w0020001750010003", [0x00200017, 0x50010003, 0xA0000044]),
    ("waba000170310a812", [0xABA00017, 0x0310A812, 0x26000104]),
    ("w808c0c2c", [0x808C0C2C]),
    ("w006000106044d030", [0x00600010, 0x6044D030]),
)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(WORDS, 1):
            K.write(out, name, frame(w))
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out278"))
