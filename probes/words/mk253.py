"""Two-hundred-and-fifty-third round: which A feeds 00000122 00000108 ..'s s7.

Kit 252: s7 0xFFDBC3 with the seeds (A_k 0x200 + 0x10k), 0x283 with A1 .. A15 all 0x500 + k; s,
e, Y moves left it.  A 16-bit read through an A (X[A + d], sign-extended) fits both.  Kit 216's
frame, p prog, one A moved per file.  Read 276 bytes.
  a01 .. a15    A_k <- 0x500 + k, the other A's at their seeds

    python3 -I mk253.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402
from mk251 import W0000012200000108  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for k in range(1, 16):
            name = "a%02d" % k
            K.write(out, name, frame(W0000012200000108, over=("lda A%d, #0x%x" % (k, 0x500 + k),)))
            f.write("%d %s one 276\n" % (k, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out253"))
