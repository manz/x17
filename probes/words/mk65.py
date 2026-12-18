"""Sixty-fifth round: three words that set A1's low bits.

In an AAC decoder on silicon 42029050 / 42029030 / 42029070 60248100 / 60248080 / 60248180 took A1
from 0x1480 to 0x1482, 0x1481, 0x1483: S2[8:7] = 2, 1, 3.  Is that (A1 & ~3) | S2[8:7], or an
absolute base?  mk11's regs files with A1 = V (seeds 0, p all 0), the word, the sweep dump (312
bytes): A1 is slot 44.
  a1_<word>_V  for word in 20c4, 20c6, 20c8 and V in 0x1234, 0x1237

    python3 -I mk65.py [OUTDIR]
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
SW, FL = M11.SW, M11.FL

WORDS = {"20c4": [0x42029050, 0x60248100], "20c6": [0x42029030, 0x60248080], "20c8": [0x42029070, 0x60248180]}


def file(word, a1, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(0)) + K.asm("lda A1, #%#x" % a1)
    return w + K.asm(*K.p_all(0)) + [K.NOP, K.NOP] + word + [K.NOP, K.NOP] + list(FL.dump())


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for name, word in WORDS.items():
            for a1 in (0x1234, 0x1237):
                i += 1
                K.write(out, "a1_%s_%x" % (name, a1), file(word, a1, i))
                f.write("%d a1_%s_%x one 312\n" % (i, name, a1))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out65"))
