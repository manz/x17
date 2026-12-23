"""Two-hundred-and-eighteenth round: 00000003 00340108 .., where x17 stops after the 406cc0a7 loop.

With 1429 x17 leaves the loop after 49 passes (as silicon), 043cd808 / 243c8008 fall through, and
00000003 00340108 ..'s six-syllable x03 (00000003 00340108 78008000 14800000 00004834 30310000) has no decode.
x17's p there: p0, p3..p6, p8, p10, p12..p14.  Each file: kit 216's frame (seeds, R1 .. R15 0;
the word; fifteen Rk += 1 markers; a jump to kit 177's readout).  A timeout is a jump out of the
frame.  Read 276 bytes.
  b0e_prog   p as x17's at 00000003 00340108 ..
  b0e_p0     p all 0
  b0e_pall   p0 .. p15 all 1

    python3 -I mk218.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402

W0000000300340108 = [0x00000003, 0x00340108, 0x78008000, 0x14800000, 0x00004834, 0x30310000]
P_0000000300340108 = (3, 4, 5, 6, 8, 10, 12, 13, 14)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("0000000300340108_prog", frame(W0000000300340108, ps=P_0000000300340108)),
        ("0000000300340108_p0", frame(W0000000300340108, ps=())),
        ("0000000300340108_pall", frame(W0000000300340108, ps=tuple(range(1, 16)))),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out218"))
