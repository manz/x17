"""Two-hundred-and-ninety-ninth round: 18c5daf7 c00e0000 ..'s "1" source, and 00c5d899 02142000 .. with A12 0.

Kit 298: 00c5d899 02142000 ..'s p4 follows A12 itself (1: 0; 2, 0x2C0: 1), not memory.  18c5daf7 c00e0000 .. writes s6 1 and
A12 1 from none of R6, R7, R10, R12, e1, Y[0x2ED6]; still 1 in kit 294's state: R11 (42e40227's
new e1, the pass count) and s8.  Kit 294's state and planting unless noted.  Read 276 bytes.
  w72_r11   18c5daf7 c00e0000 .., R11 5
  w72_s8    18c5daf7 c00e0000 .., s8 6
  w75_a0    00c5d899 02142000 .., A12 0

    python3 -I mk299.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk294 import W72, W75  # noqa: E402
from mk295 import planted  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("w72_r11", planted(W72, ("rimm R11, #5",))),
        ("w72_s8", planted(W72, ("ldi s8, #6",))),
        ("w75_a0", planted(W75, ("lda A12, #0",))),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out299"))
