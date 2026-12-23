"""Fifty-eighth round: more e1 writers.

On silicon e1 came out 0x10A1 (two more than x17 gives after mk57's wc) and later 00021fd6 07000006 .., where
x17 has 0x10A0 -> 0x80 (1273, measured before an e1 readout proved broken) -> 0x7E.
mk11's regs files (e1 = 0x7F8, seeds 0 / 1), p all 0 (312 bytes):
  wa     30168450 40173000 (ystm e2, e2, R4, ...)
  wb     90168450 40173000 (ystm e2, e2, R4, ...)
  wc     1d201016 00145590 ea1a2b00 (1273: e1 <- 0x80)

    python3 -I mk58.py [OUTDIR]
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

WORDS = {"wa": [0x30168450, 0x40173000], "wb": [0x90168450, 0x40173000], "wc": [0x1D201016, 0x00145590, 0xEA1A2B00]}


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for name, word in WORDS.items():
            for j in (0, 1):
                i += 1
                K.write(out, "%s_s%d" % (name, j), M11.regs(word, j, 0, i))
                f.write("%d %s_s%d one 312\n" % (i, name, j))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out58"))
