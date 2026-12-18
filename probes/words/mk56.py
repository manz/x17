"""Fifty-sixth round: two AAC words after the 0x381 repeat.

w384_sJ  04040230 50177000 (ystm e1, e1, R0, #2, #1, #0, s7, #3, R8): x17 sets R8 <- the new e1
         (0x7F); a decoder on silicon had R8 = 0x701 after it.
w386_sJ  20004017 28002500 00001400: x17 s5 <- 8, R4 <- 8; silicon s5 = 0x18, R8 -> 0x1451.
mk11's regs files (e1 = 0x7F8, Y:0x7F8 = 0x5A5A), p all 0 (312 bytes).

    python3 -I mk56.py [OUTDIR]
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

WORDS = {"w384": [0x04040230, 0x50177000], "w386": [0x20004017, 0x28002500, 0x00001400]}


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
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out56"))
