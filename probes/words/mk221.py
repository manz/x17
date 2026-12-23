"""Two-hundred-and-twenty-first round: 00000003 00340108 ..'s predicate, p4.

Kit 219: no single p of p3, p5, p6, p8, p10, p12, p13, p14 made 00000003 00340108 .. jump; x17's p (p0, p3..p6,
p8, p10, p12..p14) did.  Kit 216's frame.  Read 276 bytes.
  b0e_p4      p0, p4
  b0e_p4_p5   p0, p4, p5
  b0e_nop4    x17's p without p4

    python3 -I mk221.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402
from mk218 import P_0000000300340108, W0000000300340108  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("0000000300340108_p4", frame(W0000000300340108, ps=(4,))),
        ("0000000300340108_p4_p5", frame(W0000000300340108, ps=(4, 5))),
        ("0000000300340108_nop4", frame(W0000000300340108, ps=tuple(k for k in P_0000000300340108 if k != 4))),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out221"))
