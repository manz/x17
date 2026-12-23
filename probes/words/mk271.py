"""Two-hundred-and-seventy-first round: 300000f6 17065380 ...

x17 now runs 1d0330e3 00000018 ..'s repeat of 00c00019 66041006 .. / 00e00018 08428004 .. (1460, 1461) and stops at 300000f6 17065380 ..'s 300000f6 17065380
6e002034.  Kit 216's frame.  Read 276 bytes.
  b3e_prog b3e_p0 b3e_p1    p prog / all clear / all set
  b3e_e                     p prog; x17's state there: e1 0x2E70, e5 0xFFFF, e8 9, s6 3, s7 0,
                            A8 0x880, A12 0x87F, R6 0xFFE4

    python3 -I mk271.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402
from mk251 import ALL_P  # noqa: E402

W300000F617065380 = [0x300000F6, 0x17065380, 0x6E002034]
ST = ("lde e1, #0x2e70", "lde e5, #-1", "lde e8, #9", "ldi s6, #3", "ldi s7, #0", "lda A8, #0x880",
      "lda A12, #0x87f", "rimm R6, #0xffe4")


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (("300000f617065380_prog", frame(W300000F617065380)), ("300000f617065380_p0", frame(W300000F617065380, ps=())), ("300000f617065380_p1", frame(W300000F617065380, ps=ALL_P)),
             ("300000f617065380_e", frame(W300000F617065380, over=ST)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out271"))
