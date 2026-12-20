"""Two-hundred-and-seventy-second round: AAC 0xB67.

x17 now runs 0xB3E (1462) and the generic path 0xB41 .. 0xB5B (a jump there lands at 0xB67) and
stops at 0xB67's 9c05d895 660003c0.  Kit 216's frame.  Read 276 bytes.
  b67_prog b67_p0 b67_p1    p prog / all clear / all set
  b67_e                     p prog; x17's state there: e1 0x2ED9, s6 0, s7 0, R6 0, e8 9, A12 0x87F

    python3 -I mk272.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402
from mk251 import ALL_P  # noqa: E402

B67 = [0x9C05D895, 0x660003C0]
ST = ("lde e1, #0x2ed9", "ldi s6, #0", "ldi s7, #0", "lde e8, #9", "lda A12, #0x87f")


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (("b67_prog", frame(B67)), ("b67_p0", frame(B67, ps=())), ("b67_p1", frame(B67, ps=ALL_P)),
             ("b67_e", frame(B67, over=ST)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out272"))
