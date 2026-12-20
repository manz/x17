"""Two-hundred-and-eighty-third round: 0xB7C's fall-through and 0xB14's R12 on pass 2.

Silicon falls through 0xB7C once (pass 2: p3 0, p8 1 at 0xB80) and has e4 0x2ED7 there and at
0x58A after pass 1, where 0xB6F leaves 0x2ED6.  0xB7C (4c7f41cb) jumps -0x5F2 when taken, out of a
frame, so only its fall-through is kitted.  Pass 2's p3 0 fits 0xB67's p3 <- !(p3 & p4) with
p4 = (R12 == 0) at 0xB44: 0xB14's R12 write (+1 or <- 1 from 0, 1463) toggling would give it.
Kit 216's frame.  Read 276 bytes.
  b7c_f       0xB7C, p prog without p3; e4 0x2ED6 (does e4 step?)
  b7c_f8      the same without p8 as well
  b14_r1      0xB14's word, p prog without p4 (no jump); R12 1
  b14_r5      the same, R12 5

    python3 -I mk283.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk212 import PROG_P  # noqa: E402
from mk216 import frame  # noqa: E402
from mk222 import WB14  # noqa: E402

B7C = [0x4C7F41CB]


def without(*ks):
    return tuple(k for k in PROG_P if k not in ks)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("b7c_f", frame(B7C, ps=without(3), over=("lde e4, #0x2ed6",))),
        ("b7c_f8", frame(B7C, ps=without(3, 8), over=("lde e4, #0x2ed6",))),
        ("b14_r1", frame(WB14, ps=without(4), over=("rimm R12, #1",))),
        ("b14_r5", frame(WB14, ps=without(4), over=("rimm R12, #5",))),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out283"))
