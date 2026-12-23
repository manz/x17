"""Nineteenth round: where does the bcc 0014c210 40180008 go, and what is its head's s9?

mk18's wa files completed without storing anything at Y:0x700: the bcc (p0, S[8:0] = 8) left
for somewhere other than x17's W + 0x20, where the dump began.  Here the word sits at W with two
nop delay slots, then a sled of 4-syllable marker blocks at W + 4k (k = 1..96): each sets s10 = k
and jumps to OUT, which stores s10 at Y:0x700 and the head ALU's s9 at slots 1/2 (24 bits).
  k = 1         the bcc fell through (or landed at W + 4)
  k = n         landed at W + 4n; 2fa00012 2c080000: landed off the 4-grid or outside the sled
Also a sled before W (blocks at W - 4k, s10 = 0x100 + k) for a backward jump.
  bcc_sJ    seeds J
Read 12 bytes.

    python3 -I mk19.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402
import importlib.util

_spec = importlib.util.spec_from_file_location("words_mk", os.path.join(HERE, "mk.py"))
MK = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(MK)
FL = MK.FL

WA = [0x0014C210, 0x40180008]
W, BACK, AHEAD, OUT = 0x300, 32, 96, 0x700


def jmp1(at, to):
    return 0x4020000B | ((to - at) & 0xFFFF) << 5


def block(at, v):
    return K.asm("ldi s10, #%#x" % v) + [jmp1(at + 1, OUT), K.NOP, K.NOP]


def image(j):
    q = {}
    pre = list(FL.seed_set(j)) + K.asm("ldi s10, #0xbad") + K.asm(*K.p_all(0))
    pre += [K.NOP, K.NOP]
    pre += [jmp1(len(pre), W), K.NOP, K.NOP]
    assert len(pre) < W - 4 * BACK
    q.update(enumerate(pre))
    for k in range(1, BACK + 1):
        q.update((W - 4 * k + i, w) for i, w in enumerate(block(W - 4 * k, 0x100 + k)))
    q.update((W + i, w) for i, w in enumerate(WA + [K.NOP, K.NOP]))
    for k in range(1, AHEAD + 1):
        q.update((W + 4 * k + i, w) for i, w in enumerate(block(W + 4 * k, k)))
    out = K.store(10, K.YOUT) + [K.NOP] + K.out_s(9, 1) + K.asm("x17.halt") + [K.NOP, K.NOP]
    q.update((OUT + i, w) for i, w in enumerate(out))
    return K.lanes_bin(q)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, j in enumerate((0, 1, 2), 1):
            with open(os.path.join(out, "bcc_s%d.bin" % j), "wb") as g:
                g.write(image(j))
            f.write("%d bcc_s%d one 12\n" % (i, j))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out19"))
