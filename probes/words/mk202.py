"""Two-hundred-and-second round: b0a07fd3 20001200's A1 write (kit 201: A1 0x210 -> 0x2C0, e9 <- 0x3FE).

Constant 0x2C0, or A1 + 0xB0?  Both frames are p all 0.
  a500     the 69-slot readout, A1 0x500.  276 bytes.
  a0       the 69-slot readout, A1 0.  276 bytes.

    python3 -I mk202.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk184 import full  # noqa: E402
from mk201 import WORD  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("a500", full(WORD, 0, (), ("lda A1, #0x500",)), 276),
        ("a0", full(WORD, 0, (), ("lda A1, #0x0",)), 276),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, n) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one %d\n" % (i, name, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out202"))
