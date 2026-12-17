"""Thirty-third round: the next words two decoders stop on.

w2f8_sJ  1c600d56 00785230 e41a2f00 (an x16 an MP3 decoder stops on)
w1cb_sJ  be0411d6 140504a0 d3400200 (an x16 an ALAC decoder stops on)
mk11's regs files (312 bytes), p all 0, seeds 0 and 1.

    python3 -I mk33.py [OUTDIR]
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

WORDS = {"w2f8": [0x1C600D56, 0x00785230, 0xE41A2F00], "w1cb": [0xBE0411D6, 0x140504A0, 0xD3400200]}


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
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out33"))
