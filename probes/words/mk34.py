"""Thirty-fourth round: where 1c600d56 00785230 e41a2f00 goes.

mk33: the word ran away in a regs file, and a decoder's halt after it never fired.  Here, at W:
backward marker blocks at W - 8k (k = 1..40: Y:0x700 <- 0x100 + k, halt), the word, two nops,
then 0x100 one-syllable `alu s10, s10, s13, #14` (s13 = 1) and Y:0x700 <- s10, halt.
  Y:0x700 = n <= 0x100: it ran n adds (0x100 = fell through; less = landed forward)
  Y:0x700 = 0x100 + k: landed in the block at W - 8k (to within its 8 syllables)
  w2f8_pP   p all P.  Read 4 bytes.

    python3 -I mk34.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W2F8 = [0x1C600D56, 0x00785230, 0xE41A2F00]
W, BACK = 0x200, 40


def block(v):
    b = K.asm("ldi s10, #%#x" % v) + K.store(10, K.YOUT) + K.asm("x17.halt")
    assert len(b) <= 8
    return b + [K.NOP] * (8 - len(b))


def image(p):
    q = {}
    pre = K.seeds() + K.asm("ldi s13, #1", "ldi s10, #0") + K.asm(*K.p_all(p)) + [K.NOP, K.NOP]
    pre += [0x4020000B | ((W - len(pre)) & 0xFFFF) << 5, K.NOP, K.NOP]
    assert len(pre) < W - 8 * BACK
    q.update(enumerate(pre))
    for k in range(1, BACK + 1):
        q.update((W - 8 * k + i, x) for i, x in enumerate(block(0x100 + k)))
    body = W2F8 + [K.NOP, K.NOP] + K.asm(*["alu s10, s10, s13, #14"] * 0x100)
    body += [K.NOP, K.NOP] + K.store(10, K.YOUT) + [K.NOP] + K.asm("x17.halt") + [K.NOP, K.NOP]
    q.update((W + i, x) for i, x in enumerate(body))
    return K.lanes_bin(q)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, p in enumerate((0, 1), 1):
            with open(os.path.join(out, "w2f8_p%d.bin" % p), "wb") as g:
                g.write(image(p))
            f.write("%d w2f8_p%d one 4\n" % (i, p))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out34"))
