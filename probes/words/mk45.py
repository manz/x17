"""Forty-fifth round: two stores that also write s4.

In a decoder on silicon 9c85d055 20838c00 stored s4 at Y:[e1] and then had s4 = 1, and
428215af 20838202 stored that s4 (1) two up and left s4 = 0 (and e2 <- 0x10AD).  mk11's regs
files (e1 = 0x7F8, Y:0x7F8 = 0x5A5A) with Y:0x7F4..0x7FE also seeded 0x5A5A and read back after
the dump into slots 78..88.  Read 356 bytes.
  w2074_sJ   9c85d055 20838c00
  w2076_sJ   428215af 20838202

    python3 -I mk45.py [OUTDIR]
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
SW, FL, MK = M11.SW, M11.FL, M11.MK

WORDS = {"w2074": [0x9C85D055, 0x20838C00], "w2076": [0x428215AF, 0x20838202]}
WIN = range(0x7F4, 0x7FF)


def file(word, j, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(j)) + K.asm("ldi s9, #0x5a5a")
    for a in WIN:
        w += K.store(9, a) + [K.NOP]
    w += M11.prep(j) + K.asm(*K.p_all(0)) + [K.NOP, K.NOP] + word + [K.NOP, K.NOP] + list(FL.dump())
    for k, a in enumerate(WIN):
        w += K.asm("lde e15, #%#x" % a) + [K.NOP] + K.asm("ldy s9, e15") + [K.NOP, K.NOP] + K.store(9, K.YOUT + 2 * (78 + k)) + [K.NOP]
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for name, word in WORDS.items():
            for j in (0, 1):
                i += 1
                K.write(out, "%s_s%d" % (name, j), file(word, j, i))
                f.write("%d %s_s%d one 356\n" % (i, name, j))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out45"))
