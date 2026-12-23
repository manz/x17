"""Two-hundred-and-fifty-ninth round: 1d0330e3 00000018 ..'s p and e3 sources.

Kit 258: 1d0330e3 00000018 b0008000 8a800000 00004002 00310010 writes s6 <- 0 and e3 <-
0x10AA always; with p prog / all set e5 <- 0xFFFF, R1 <- R2 <- old e5, p4 <- 0; with p all clear
e5 <- e5 - 1, R1 / R2 kept, p4 <- 1.  Kit 216's frame.  Read 276 bytes.
  p01 .. p15    p all clear but p_k
  e_all         p prog; e2 .. e15 <- 0x2000 + 0x100k
  e5_0          p all clear; e5 0 (does the arm follow e5 too?)

    python3 -I mk259.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402
from mk258 import W1D0330E300000018  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("p%02d" % k, frame(W1D0330E300000018, ps=(k,))) for k in range(1, 16)]
    files.append(("e_all", frame(W1D0330E300000018, over=tuple("lde e%d, #0x%x" % (k, 0x2000 + 0x100 * k) for k in range(2, 16)))))
    files.append(("e5_0", frame(W1D0330E300000018, ps=(), over=("lde e5, #0",))))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out259"))
