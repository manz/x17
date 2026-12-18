"""Eighty-second round: an AAC x03 that x17 refuses.

0x7D6 00000003 0e080040 10000000 40000000 00000000 0020c010 (x03, 6 syllables).  In the decoder
silicon's only visible change over it is e8 0x2EC7 -> 0x480, with A12 = 0x480 (Y:0x14E4 also holds
0x480).  mk11's regs files (312 bytes): seeds 0 / 1 with p all 1, seeds 0 with p all 0.  e8 = the
A12 seed names A12; another value names a load.

    python3 -I mk82.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk11", os.path.join(HERE, "mk11.py"))
M11 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M11)

W = [0x00000003, 0x0E080040, 0x10000000, 0x40000000, 0x00000000, 0x0020C010]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (j, p) in enumerate(((0, 1), (1, 1), (0, 0)), 1):
            K.write(out, "w7d6_s%d_p%d" % (j, p), M11.regs(W, j, p, i))
            f.write("%d w7d6_s%d_p%d one 312\n" % (i, j, p))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out82"))
