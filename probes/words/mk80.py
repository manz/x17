"""Eightieth round: the word that ends an AAC decoder's 0x701..0x7C1 loop.

0x7BD 003801d6 18a82040 a042a100 (x16, S1 class 000, S2 class 101; x17 changes nothing).  Silicon
clears p1 there (1 -> 0; p2 1, p4 1, R7 1, A8 1, R12 1 around it), which lets 0x7C1's br fall
through.  mk11's regs files (312 bytes): seeds 0 / 1 with p all 1, seeds 0 with p all 0.

    python3 -I mk80.py [OUTDIR]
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

W = [0x003801D6, 0x18A82040, 0xA042A100]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (j, p) in enumerate(((0, 1), (1, 1), (0, 0)), 1):
            K.write(out, "w7bd_s%d_p%d" % (j, p), M11.regs(W, j, p, i))
            f.write("%d w7bd_s%d_p%d one 312\n" % (i, j, p))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out80"))
