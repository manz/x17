"""Three-hundred-and-fifty-first round: does 189dd004 0002a504 .. or 80a00010 a80a0000 store through e8.

Silicon's packet 0 reaches caa0010b (e8 0x13BC, Y:0x13BA 0) but neither 00027557 0006a200 .. nor 6005d926, and
Y:0x13BA is 1 by 0x9C0: the route leaves the block at 189dd004 0002a504 .. (189dd004 0002a504 0000006a
00180000 00000000 41000000; x17 steps e8 by - 2 and reads) or 80a00010 a80a0000 80a00010 a80a0000.
  m_Q_P     zero seeds but e8 = 0x904 and s5 = 8; Y:0x900 .. 0x907 <- 0xA0 .. 0xA7 first; p all P;
            the word; then Y:0x900 .. 0x907 and e8 out (slots 0 .. 8).  Read 36 bytes.
A slot that moved off 0xA0 + i names the store.  Wipe first.

    python3 -I mk351.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk330 import zero_seeds  # noqa: E402

WORDS = {0x189DD0040002A504: [0x189DD004, 0x0002A504, 0x0000006A, 0x00180000, 0, 0x41000000],
         0x80A00010A80A0000: [0x80A00010, 0xA80A0000]}
BASE = 0x900


def kit(word, p):
    w = []
    for i in range(8):
        w += K.asm("ldi s9, #%#x" % (0xA0 + i)) + [K.NOP] + K.store(9, BASE + i) + [K.NOP]
    w += zero_seeds() + K.asm(*K.p_all(p), "lde e8, #%#x" % (BASE + 4), "ldi s5, #8") + [K.NOP] * 3
    w += word + [K.NOP] * 6
    w += K.out_e(8, 8)
    for i in range(8):
        w += K.asm("lde e2, #%#x" % (BASE + i)) + [K.NOP] * 3 + K.asm("ldy s9, e2") + [K.NOP, K.NOP]
        w += K.out_s(9, i)
    return w + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for q, word in WORDS.items():
            for p in (0, 1):
                i += 1
                K.write(out, "m_%x_%d" % (q, p), kit(word, p))
                f.write("%d m_%x_%d one 36\n" % (i, q, p))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out351"))
