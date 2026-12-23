"""Third round for mk.py's words.

0x3b3's x19 jumps on p14 alone (mk2: only wjp14_p14 hung, its q wandering 0x19A4, 0x25B3, 0x1B48),
so the target lies outside mk2's sled.  Here the sled fills every free q from the program's end
to 0x40FF, ending in the dump at 0x4100.
  wjp14_p14_sJ   p14 alone set, seed set J (0, 1): s12 = 0x111 and s14 = n means it landed at
                q 0x4100 - n; a target that moves with J reads a register.

mk2's 0x1cf / 0x13e files all hung at q 4036600a, past their halt, controls included; mk.py's did
not.  The difference was mk2's `lde e1` / `lde e3` after the store.  The st.y pair leaves
e1 = 0x3E00 (its own immediate), so here the test word is stored at Y:0x3E00 and e1 already
points at it: no lde at all.  Slot 76 = Y:0x3E00 afterwards.
  w1cf_sJ, w1cf_s5_sJ, w13e_sJ  Y:0x3E00 = 0x8123
  w13e_lo_sJ                    Y:0x3E00 = 0x0123 (x17 predicts s13 = A13 = 0x123)
  diag_lde                      mk2's prep (lde e1, lde e3) then w13e_lo: hangs if the lde do it
All 312 bytes, one arm.

    python3 -I mk3.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk2", os.path.join(HERE, "mk2.py"))
M2 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M2)
MK, SW, FL = M2.MK, M2.SW, M2.FL

YA = 0x3E00
SLED_HI = 0x4100


def readback():
    return K.asm("lde e15, #%#x" % YA) + [K.NOP] + K.asm("ldy s9, e15") + [K.NOP, K.NOP] + K.out_s(9, 76)


def tail():
    return list(FL.dump()) + readback() + K.asm("x17.halt")


def wjp14(j, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(j))
    w += K.asm(*K.p_all(0)) + K.asm("x18.pset p14", "ldi s12, #0x111", "ldi s13, #1", "ldi s14, #0")
    w += [K.NOP, K.NOP] + MK.WORDS["wjp14"] + [K.NOP, K.NOP] + K.asm("ldi s12, #0x777") + tail()
    q = dict(enumerate(w))
    for i in range(len(w) + 8, SLED_HI):
        q[i] = M2.SLED_ALU
    for i, x in enumerate(tail()):
        q[SLED_HI + i] = x
    return K.lanes_bin(q)


def yprep(v, j):
    s = v - 0x10000 if v & 0x8000 else v
    return K.asm("ldi s9, #%d" % s) + K.store(9, YA) + [K.NOP] + K.asm("ldi s9, #%d" % MK.SEED_S9[j])


def ywords(word, v, j, index, prep=None):
    p = prep if prep is not None else yprep(v, j)
    return (SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(j)) + p
            + K.asm(*K.p_all(1)) + [K.NOP, K.NOP] + word + [K.NOP, K.NOP] + tail()[:-1])


def main(out):
    os.makedirs(out, exist_ok=True)
    i = 0
    with open(os.path.join(out, "INDEX"), "w") as f:
        for j in (0, 1):
            i += 1
            with open(os.path.join(out, "wjp14_p14_s%d.bin" % j), "wb") as g:
                g.write(wjp14(j, i))
            f.write("%d wjp14_p14_s%d one 312\n" % (i, j))
        for name, v in (("w40000228", 0x8123), ("w40000228_s5", 0x8123), ("wb416a02b", 0x8123), ("wb416a02b_lo", 0x0123)):
            for j in (0, 1):
                i += 1
                K.write(out, "%s_s%d" % (name, j), ywords(MK.WORDS[name.replace("_lo", "")], v, j, i))
                f.write("%d %s_s%d one 312\n" % (i, name, j))
        i += 1
        K.write(out, "diag_lde", ywords(MK.WORDS["wb416a02b"], 0x0123, 0, i, prep=M2.yprep(0x0123, 0)))
        f.write("%d diag_lde one 312\n" % i)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out3"))
