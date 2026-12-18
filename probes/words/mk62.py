"""Sixty-second round: the repeating words at their own addresses.

mk61's p10-set sequences ran past the readout.  If the repeat's body ends at a fixed q (or a q
relative to where the words sit in the decoder), the words must sit where the decoder has them.
Here q 0 jumps to the sequence placed at the decoder's addresses, with the readout (mk61's slots
0..7 = s1, s3, s5, R4, R5, R8, R10, e1) and a halt where the decoder continues.  Read 32 bytes.
  at381     0x381, 0x384, 0x386 as in mk61; readout at 0x389
  at381_p0  p10 clear
  at329     0x329, 0x32C; readout at 0x32E
  at329_p0  p10 clear

    python3 -I mk62.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk61", os.path.join(HERE, "mk61.py"))
M61 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M61)


def jmp1(at, to):
    return 0x4020000B | ((to - at) & 0xFFFF) << 5


def image(placed, start, out_at, regs, ps):
    q = {}
    pre = K.seeds() + M61.zeros() + K.asm(*regs)
    pre += K.asm(*["x18.pset p%d" % k if k in ps else "x18.pclr p%d" % k for k in range(1, 16)]) + [K.NOP, K.NOP]
    pre += [jmp1(len(pre), start), K.NOP, K.NOP]
    assert len(pre) < 0x300
    q.update(enumerate(pre))
    for at, word in placed:
        q.update((at + i, w) for i, w in enumerate(word))
    tail = M61.readout() + K.asm("x17.halt") + [K.NOP, K.NOP]
    q.update((out_at + i, w) for i, w in enumerate(tail))
    return K.lanes_bin(q)


def main(out):
    os.makedirs(out, exist_ok=True)
    r381 = ["ldi s1, #0x480", "rimm R6, #4", "rimm R8, #0x144e", "rimm R10, #2", "lde e1, #0x144e"]
    r329 = ["rimm R4, #0x109f", "rimm R10, #2", "lde e1, #0x109f"]
    p381 = [(0x381, M61.W381), (0x384, M61.W384), (0x386, M61.W386)]
    p329 = [(0x329, M61.W329), (0x32C, M61.W32C)]
    files = [("at381", p381, 0x381, 0x389, r381, M61.LIVE), ("at381_p0", p381, 0x381, 0x389, r381, M61.LIVE - {10}),
             ("at329", p329, 0x329, 0x32E, r329, M61.LIVE), ("at329_p0", p329, 0x329, 0x32E, r329, M61.LIVE - {10})]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, placed, start, oat, regs, ps) in enumerate(files, 1):
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(image(placed, start, oat, regs, ps))
            f.write("%d %s one 32\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out62"))
