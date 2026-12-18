"""Fifty-seventh round: where an AAC decoder's e1 comes from after its countdown.

On silicon e1 = 0x10A1 entering 0x32C, where x17 (which writes no e1 in 0x315..0x32B) has 0.
mk11's regs files (e1 = 0x7F8, seeds 0 / 1), p all 0 and all 1 (312 bytes):
  w322   20001817 68000501 00140066 (x17: e2 <- R4 + 3, e9 -= 1)
  w329   20003017 600105d1 61fe7800 (x17: e2 <- 0x1099; the x17sty form 968 measured)
  w31c   0084fc42 00000008 00000000 00200000 02562848 c0024204 (x17: s9 <- X, R4 <- 0x109F)

    python3 -I mk57.py [OUTDIR]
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

WORDS = {"w322": [0x20001817, 0x68000501, 0x00140066], "w329": [0x20003017, 0x600105D1, 0x61FE7800],
         "w31c": [0x0084FC42, 0x00000008, 0x00000000, 0x00200000, 0x02562848, 0xC0024204]}


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for name, word in WORDS.items():
            for j, p in ((0, 0), (1, 0), (0, 1)):
                i += 1
                K.write(out, "%s_s%d_p%d" % (name, j, p), M11.regs(word, j, p, i))
                f.write("%d %s_s%d_p%d one 312\n" % (i, name, j, p))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out57"))
