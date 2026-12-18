"""Seventy-ninth round: where an AAC routine's e2 = 0x14EB comes from.

0x1F60 00a75c02 20000110 00000000 03000000 40021028 e0020604 (x02, 6 syllables; x17: s5 <- 0 and an
X store, no e2 write).  Silicon: e2 0x13BE before, 0x14EB after; x17 enters with s5 = 0x14EC.
mk11's seeds 0 frame (p all 0) with e2 = 0x13BE and s5 = V; slots 0..4 = e2, s5, e1, e3, e4
(20 bytes).  V = 0x14EC (decoder), 0x14ED, 0x0123.

    python3 -I mk79.py [OUTDIR]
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
FL = M11.FL

W = [0x00A75C02, 0x20000110, 0x00000000, 0x03000000, 0x40021028, 0xE0020604]


def kit(v):
    w = list(FL.seed_set(0)) + M11.prep(0) + K.asm("lde e2, #0x13be", "ldi s5, #%#x" % v) + K.asm(*K.p_all(0))
    w += [K.NOP, K.NOP] + W + [K.NOP, K.NOP, K.NOP]
    return w + K.out_e(2, 0) + K.out_s(5, 1) + K.out_e(1, 2) + K.out_e(3, 3) + K.out_e(4, 4)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, v in enumerate((0x14EC, 0x14ED, 0x0123), 1):
            K.write(out, "w1f60_s5_%x" % v, kit(v))
            f.write("%d w1f60_s5_%x one 20\n" % (i, v))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out79"))
