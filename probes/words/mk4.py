"""Fourth round for mk.py's words.

mk3: 0x3b3's x19 at q 0xA4 with p14 alone landed at q 0x1758 (seed set 0) and 0x1759 (set 1):
0x1758 - 0xA4 = 0x16B4 = w1[31:18].  Relative or absolute, and why set 1 is one later, are open.
  wjp14_qQQQ_sJ  the bundle at q 0xA4 + pad (pad nops before it), seed set J (0..2), p14 alone;
                sled and dump as mk3: s12 = 0x111 and s14 = n means it landed at 0x4100 - n.

mk2's and mk3's 0x1cf / 0x13e files hung past their end because `tail()[:-1]` cut the 3-syllable
halt to 2 syllables (a broken bundle before program()'s own halt).  Here the tail ends cleanly.
  w1cf_sJ, w1cf_s5_sJ, w13e_sJ  Y:0x3E00 = 0x8123, e1 = 0x3E00 (the st.y pair's own immediate)
  w13e_lo_sJ                    Y:0x3E00 = 0x0123 (x17 predicts s13 = A13 = 0x123)
All 312 bytes, one arm.

    python3 -I mk4.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk3", os.path.join(HERE, "mk3.py"))
M3 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M3)
MK, M2, SW, FL = M3.MK, M3.M2, M3.SW, M3.FL


def wjp14(pad, j, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(j))
    w += K.asm(*K.p_all(0)) + K.asm("x18.pset p14", "ldi s12, #0x111", "ldi s13, #1", "ldi s14, #0")
    w += [K.NOP] * (2 + pad)
    bq = len(w)
    w += MK.WORDS["wjp14"] + [K.NOP, K.NOP] + K.asm("ldi s12, #0x777") + M3.tail()
    q = dict(enumerate(w))
    for i in range(len(w) + 8, M3.SLED_HI):
        q[i] = M2.SLED_ALU
    for i, x in enumerate(M3.tail()):
        q[M3.SLED_HI + i] = x
    return bq, K.lanes_bin(q)


def ywords(word, v, j, index):
    return (SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(j)) + M3.yprep(v, j)
            + K.asm(*K.p_all(1)) + [K.NOP, K.NOP] + word + [K.NOP, K.NOP] + list(FL.dump()) + M3.readback())


def main(out):
    os.makedirs(out, exist_ok=True)
    i = 0
    with open(os.path.join(out, "INDEX"), "w") as f:
        for pad in (0, 0x40, 0x101):
            for j in (0, 1, 2):
                i += 1
                bq, data = wjp14(pad, j, i)
                name = "wjp14_q%03x_s%d" % (bq, j)
                with open(os.path.join(out, name + ".bin"), "wb") as g:
                    g.write(data)
                f.write("%d %s one 312\n" % (i, name))
        for name, v in (("w40000228", 0x8123), ("w40000228_s5", 0x8123), ("wb416a02b", 0x8123), ("wb416a02b_lo", 0x0123)):
            for j in (0, 1):
                i += 1
                K.write(out, "%s_s%d" % (name, j), ywords(MK.WORDS[name.replace("_lo", "")], v, j, i))
                f.write("%d %s_s%d one 312\n" % (i, name, j))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out4"))
