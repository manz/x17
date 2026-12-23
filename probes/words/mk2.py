"""Second round for mk.py's words.

q 0x3b3's x19 (wjp14) left the program with p1..p15 all set and hung at q 0x4003..0x400A in
every file, wherever the bundle sat: an absolute target, or one far away.
  wjp14_pK   p1..p15 clear except pK: seeds, s12 = 0x111, s13 = 1, s14 = 0, the bundle, two nops,
            s12 = 0x777, dump, halt.  A landing sled of `alu s14, s14, s13, #14` fills q 0x3800 to
            0x40FF and ends in the same dump: s12 = 0x777 means no jump; s12 = 0x111 means it
            landed in the sled at q 0x4100 - s14.  A hang means the target is outside it.

mk.py's 0x1cf and 0x13e files ran with e1 = 0x3E00, not 0x7F8: the st.y pair that stored
Y:0x7F8 also loads e1 from its own immediate.  Here e1 and e3 are set after the store.
  w1cf*_rJ  as mk.py, Y:0x7F8 = 0x8123 then e1 = e3 = 0x7F8; slot 76 = Y:0x7F8.
  w13e_rJ   the same; w13e_lo_rJ with Y:0x7F8 = 0x0123 (the modelled case).
All 312 bytes.

    python3 -I mk2.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk", os.path.join(HERE, "mk.py"))
MK = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(MK)
SW, FL = MK.SW, MK.FL

SLED_LO, SLED_HI = 0x3800, 0x4100
SLED_ALU = K.asm("alu s14, s14, s13, #14")[0]


def tail():
    return list(FL.dump()) + MK.readback() + K.asm("x17.halt")


def wjp14(k, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(0))
    w += K.asm(*K.p_all(0)) + K.asm("x18.pset p%d" % k, "ldi s12, #0x111", "ldi s13, #1", "ldi s14, #0")
    w += [K.NOP, K.NOP] + MK.WORDS["wjp14"] + [K.NOP, K.NOP] + K.asm("ldi s12, #0x777") + tail()
    q = dict(enumerate(w))
    assert len(w) < SLED_LO
    for i in range(SLED_LO, SLED_HI):
        q[i] = SLED_ALU
    for i, x in enumerate(tail()):
        q[SLED_HI + i] = x
    return K.lanes_bin(q)


def yprep(v, j):
    s = v - 0x10000 if v & 0x8000 else v
    w = K.asm("ldi s9, #%d" % s) + K.store(9, MK.YD) + [K.NOP]
    return w + K.asm("lde e1, #%#x" % MK.YD, "lde e3, #%#x" % MK.YD, "ldi s9, #%d" % MK.SEED_S9[j])


def ywords(word, v, j, index):
    return (SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(j)) + yprep(v, j)
            + K.asm(*K.p_all(1)) + [K.NOP, K.NOP] + word + [K.NOP, K.NOP] + tail()[:-1])


def main(out):
    os.makedirs(out, exist_ok=True)
    i = 0
    with open(os.path.join(out, "INDEX"), "w") as f:
        for k in range(1, 16):
            i += 1
            with open(os.path.join(out, "wjp14_p%d.bin" % k), "wb") as g:
                g.write(wjp14(k, i))
            f.write("%d wjp14_p%d one 312\n" % (i, k))
        for name, v in (("w40000228", 0x8123), ("w40000228_s5", 0x8123), ("w40000228_k3", 0x8123), ("wb416a02b", 0x8123),
                        ("wb416a02b_lo", 0x0123)):
            word = MK.WORDS[name.replace("_lo", "")]
            for j in (0, 1):
                i += 1
                K.write(out, "%s_r%d" % (name, j), ywords(word, v, j, i))
                f.write("%d %s_r%d one 312\n" % (i, name, j))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out2"))
