"""Eighty-fifth round: an AAC x03 that x17 refuses (0x18C9).

00000003 00680000 18000000 40180000 00000818 30204000 (x03, 6 syllables).  mk11's regs files
(312 bytes): seeds 0 / 1 with p all 1, seeds 0 with p all 0.

    python3 -I mk85.py [OUTDIR]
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

W = [0x00000003, 0x00680000, 0x18000000, 0x40180000, 0x00000818, 0x30204000]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (j, p) in enumerate(((0, 1), (1, 1), (0, 0)), 1):
            K.write(out, "w18c9_s%d_p%d" % (j, p), M11.regs(W, j, p, i))
            f.write("%d w18c9_s%d_p%d one 312\n" % (i, j, p))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out85"))
