"""Sixtieth round: which of five words writes e1?

Silicon's e1 came out 00021fd6 07000006 .. (= R8 + 2, R8 = 0x144E from wa), where x17 has 0x7F.
mk11's regs files (e1 = 0x7F8, seeds 0 / 1), p all 0 (312 bytes):
  wa     c40289d6 13004000 8000000c
  wb     00000062 00000000 00000000 00200000 64000828 c00000a2
  wc     60150450 40177009
  wd     30150450 40171008
  we     20170450 40175009

    python3 -I mk60.py [OUTDIR]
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

WORDS = {"wa": [0xC40289D6, 0x13004000, 0x8000000C],
         "wb": [0x00000062, 0x00000000, 0x00000000, 0x00200000, 0x64000828, 0xC00000A2],
         "wc": [0x60150450, 0x40177009], "wd": [0x30150450, 0x40171008], "we": [0x20170450, 0x40175009]}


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
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out60"))
