"""Thirty-sixth round: the earliest AAC split, and two new stops.

w381_sJ  28200017 60012d50 61fcb804: in a decoder on silicon s1 0x480 -> 0xC80 and s3 0 -> 2, with
         R5 = 0x400; x17 writes only R5 <- 0x400.  mk11's regs files, p all 0.
w1b8_sJ  3e02f230 e02014c3 (an MP3 decoder stops on it)
w254_sJ  00800036 36006000 00004638 (an ALAC decoder stops on it)
All 312 bytes.

    python3 -I mk36.py [OUTDIR]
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

WORDS = {"w381": [0x28200017, 0x60012D50, 0x61FCB804], "w1b8": [0x3E02F230, 0xE02014C3],
         "w254": [0x00800036, 0x36006000, 0x00004638]}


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
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out36"))
