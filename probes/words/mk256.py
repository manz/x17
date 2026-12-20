"""Two-hundred-and-fifty-sixth round: AAC 0xB2D.

x17 now runs 0xB27 (1454) and stops at 0xB2D's 10c00137 9006a800 8c080839.  Kit 216's frame
(seeds, R zeroed, the word, fifteen R markers, OUT 0x100): R1 .. R15 read one high where a marker
ran.  Read 276 bytes.
  b2d_prog    p prog
  b2d_p0      p all clear
  b2d_p1      p all set
  b2d_e       p prog; x17's state at 0xB2D: e1 0x2A71, s3 0x1F, s6 0xFFFFE1, s7 0, R6 0x22

    python3 -I mk256.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402
from mk251 import ALL_P  # noqa: E402

B2D = [0x10C00137, 0x9006A800, 0x8C080839]
B2D_STATE = ("lde e1, #0x2a71", "ldi s3, #0x1f", "ldi s6, #-0x1f", "ldi s7, #0", "rimm R6, #0x22")


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("b2d_prog", frame(B2D)),
        ("b2d_p0", frame(B2D, ps=())),
        ("b2d_p1", frame(B2D, ps=ALL_P)),
        ("b2d_e", frame(B2D, over=B2D_STATE)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out256"))
