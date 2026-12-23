"""Three-hundred-and-third round: who writes Y:0x2ED7 (4180022a's R6 on pass 2)?

x17 now matches silicon at 4405dae6's second arrival, but at 9c000016 00150000 .. silicon has e4 0x14E5 (x17 0x14E4):
30a72404 00a0051a .. writes e4 <- R6 + 0x14E4 (1353) and 4180022a loads R6 <- Y[0x2ED7], so silicon's Y:0x2ED7 is 1
there and x17's 0.  18c5daf7 c00e0000 .. sets e4 0x2ED7 just before 00c5d899 02142000 .. / 1c000015 26c383a0.  Kit 300's readback frame
(R11 5, e1 4, s6 7), reading Y:0x2ED7 (planted 0x1234).  Read 276 bytes.
  r72_7a     18c5daf7 c00e0000 .. .. 0xB7A
  r75_e4     00c5d899 02142000 .. alone, e4 0x2ED7
  r79_e4     1c000015 26c383a0 alone, e4 0x2ED7, e1 0x2EC4
  ctrl       no words

    python3 -I mk303.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk300  # noqa: E402
from mk294 import W72, W75, W79  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    mk300.ADDR = 0x2ED7
    files = (
        ("r72_7a", mk300.frame(W72 + W75 + W79)),
        ("r75_e4", mk300.frame(W75, ("lde e4, #0x2ed7",))),
        ("r79_e4", mk300.frame(W79, ("lde e4, #0x2ed7", "lde e1, #0x2ec4"))),
        ("ctrl", mk300.frame([])),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out303"))
