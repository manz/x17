"""Two-hundred-and-eighty-second round: does 4180028a post-modify e4 by an R?

Silicon reaches 4405dae6 (after pass 1) with e4 0x2ED7; 5005dac6 writes e4 <- 0x2ED6 and kit 275 saw
4180028a (4180028a, R6 <- Y[e4]) leave e4 alone, but with R zeroed.  In the program R7 and R10 are 1
there.  Here R_k = 0x10k (k != 6) going in; e4 0x2ED6; Y:0x2ED6 planted 0x1234.  Kit 216's frame
(OUT 0x140), p prog.  Read 276 bytes.
  b70_r     the R seeds
  b70_r0    R zero (kit 275's b70 again)

    python3 -I mk282.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk275  # noqa: E402

RS = tuple("rimm R%d, #0x%x" % (k, 0x10 * k) for k in range(1, 16) if k != 6)


def main(out):
    os.makedirs(out, exist_ok=True)
    mk275.PLANT = ((0x2ED6, 0x1234),)
    files = (("4180028a_r", mk275.planted(mk275.W4180028A, ("lde e4, #0x2ed6",) + RS)),
             ("4180028a_r0", mk275.planted(mk275.W4180028A, ("lde e4, #0x2ed6",))))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out282"))
