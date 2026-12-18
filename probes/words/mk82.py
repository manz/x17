"""Eighty-second round: does an x03 that x17 refuses load e8?

00000003 0e080040 10000000 40000000 00000000 0020c010 (x03, 6 syllables).  mk11's regs files
(312 bytes): seeds 0 / 1 with p all 1, seeds 0 with p all 0.  e8 = the A12 seed names A12;
another value names a load.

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
            K.write(out, "wa_s%d_p%d" % (j, p), M11.regs(W, j, p, i))
            f.write("%d wa_s%d_p%d one 312\n" % (i, j, p))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out82"))
