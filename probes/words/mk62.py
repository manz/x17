"""Sixty-second round: the repeating words at fixed q.

mk61's p10-set sequences ran past the readout.  If the repeat's body ends at a fixed q, the words
must sit at that q.  Here q 0 jumps to the sequence placed at fixed q, with the readout (mk61's
slots 0..7 = s1, s3, s5, R4, R5, R8, R10, e1) and a halt right after it.  Read 32 bytes.
  ata     mk61's wa, wb, wc at q 28200017 60012d50 .., 04040230 50177000, 20004017 28002500 .., state as seqa; readout at q b8029cf6 f3000000 ..
  ata_p0  p10 clear
  atb     mk61's wd, we at q 20003017 600105d1 .., 04040230 48173000, state as seqb; readout at q 40c00648
  atb_p0  p10 clear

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
    ra = ["ldi s1, #0x480", "rimm R6, #4", "rimm R8, #0x144e", "rimm R10, #2", "lde e1, #0x144e"]
    rb = ["rimm R4, #0x109f", "rimm R10, #2", "lde e1, #0x109f"]
    pa = [(0x381, M61.WA), (0x384, M61.WB), (0x386, M61.WC)]
    pb = [(0x329, M61.WD), (0x32C, M61.WE)]
    files = [("ata", pa, 0x381, 0x389, ra, M61.LIVE), ("ata_p0", pa, 0x381, 0x389, ra, M61.LIVE - {10}),
             ("atb", pb, 0x329, 0x32E, rb, M61.LIVE), ("atb_p0", pb, 0x329, 0x32E, rb, M61.LIVE - {10})]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, placed, start, oat, regs, ps) in enumerate(files, 1):
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(image(placed, start, oat, regs, ps))
            f.write("%d %s one 32\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out62"))
