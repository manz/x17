"""Fifty-ninth round: more e1 candidates in an AAC decoder.

Silicon's e1 was 0x10A1 entering 0x32C (x17: 0x109F after 0x31C) and 0x1450 entering 0x384 (x17:
0x7E).  mk11's regs files (e1 = 0x7F8, seeds 0 / 1), p all 0 (312 bytes):
  w32c   04040230 48173000 (ystm e1, e1, R0, ..., s3, #3, R4: R4 <- new e1)
  w33c   c0000003 c0000002 b0174000 8080000b 00004000 001e8000 (x17 steps e1 down by 1 per pass)
  w373   40041817 68000581 00140066 (x17: e2 <- R? + ..., e9 -= 1)

    python3 -I mk59.py [OUTDIR]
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

WORDS = {"w32c": [0x04040230, 0x48173000], "w33c": [0xC0000003, 0xC0000002, 0xB0174000, 0x8080000B, 0x00004000, 0x001E8000],
         "w373": [0x40041817, 0x68000581, 0x00140066]}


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
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out59"))
