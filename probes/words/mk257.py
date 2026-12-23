"""Two-hundred-and-fifty-seventh round: where 10c00137 9006a800 ..'s e5 (0x107F) comes from.

Kit 256: 10c00137 9006a800 8c080839 writes e8 <- 9, A8 + 1, s6 <- e3 + R6, p4 <- 1 and
e5 <- 0x107F with the seeds (e5 0x1050, e7 0x1070: e7 + 0xF or e5 + 0x2F, or another source).
Kit 216's frame, p prog.  Read 276 bytes.
  e_all   e2 .. e15 <- 0x2000 + 0x100k (e5 = e_k + c names k with c < 0x100)
  e5_mv   e5 <- 0x3000
  e7_mv   e7 <- 0x3000
  a_all   A1 .. A15 <- 0x500 + 0x10k
  r_all   R1 .. R8 <- 0x40 + k (over the zeroing)

    python3 -I mk257.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402
from mk256 import W10C001379006A800  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("e_all", frame(W10C001379006A800, over=tuple("lde e%d, #0x%x" % (k, 0x2000 + 0x100 * k) for k in range(2, 16)))),
        ("e5_mv", frame(W10C001379006A800, over=("lde e5, #0x3000",))),
        ("e7_mv", frame(W10C001379006A800, over=("lde e7, #0x3000",))),
        ("a_all", frame(W10C001379006A800, over=tuple("lda A%d, #0x%x" % (k, 0x500 + 0x10 * k) for k in range(1, 16)))),
        ("r_all", frame(W10C001379006A800, over=tuple("rimm R%d, #0x%x" % (k, 0x40 + k) for k in range(1, 9)))),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out257"))
