"""Eighth round: 0x3b3's x19 stores to Y:[e1].

mk4-mk7: the jump is q + w1[31:18] (290520f5 b60f7000) on p14 alone, whatever s, e, A, R hold.  The hangs
were a Y store through e1 landing on the sled: mk3's sled and dump at q 0x4000.. sit in the
replay's high runs, which overlay Y at 0x22038000.. (set 1's e1 = 0x2031 overwrote q 0x4066, set 2's
0x214B q 0x4297, all_1000's 0x0010 q 0x4024: the hangs at 0x4067, 0x4297, 0x4041).
Here e1 = 0x7F8 with Y:0x7F8 = 0x5A5A, and slot 76 reads Y:0x7F8 back.
  wjp14_pP_sJ   p14 = P (0, 1), seed set J (0, 1); no sled needed with P = 0, mk3's with P = 1
               (now safe: the store goes to Y:0x7F8).  Slot 76's value names the stored source.
All 312 bytes, one arm.

    python3 -I mk8.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk7", os.path.join(HERE, "mk7.py"))
M7 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M7)
M3, M2, MK, SW, FL = M7.M3, M7.M2, M7.MK, M7.SW, M7.FL


def prep(j):
    w = K.asm("ldi s9, #0x5a5a") + K.store(9, MK.YD) + [K.NOP]
    return w + K.asm("lde e1, #%#x" % MK.YD, "ldi s9, #%d" % MK.SEED_S9[j])


def wjp14(p, j, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(j)) + prep(j)
    w += K.asm(*K.p_all(0)) + K.asm("ldi s12, #0x111", "ldi s13, #1", "ldi s14, #0")
    if p:
        w += K.asm("x18.pset p14")
    w += [K.NOP, K.NOP]
    bq = len(w)
    w += MK.WORDS["wjp14"] + [K.NOP, K.NOP] + K.asm("ldi s12, #0x777")
    tail = list(FL.dump()) + MK.readback() + K.asm("x17.halt")
    w += tail
    q = dict(enumerate(w))
    for i in range(len(w) + 8, M3.SLED_HI):
        q[i] = M2.SLED_ALU
    for i, x in enumerate(tail):
        q[M3.SLED_HI + i] = x
    return bq, K.lanes_bin(q)


def main(out):
    os.makedirs(out, exist_ok=True)
    i = 0
    with open(os.path.join(out, "INDEX"), "w") as f:
        for p in (0, 1):
            for j in (0, 1):
                i += 1
                bq, data = wjp14(p, j, i)
                name = "wjp14_p%d_s%d" % (p, j)
                with open(os.path.join(out, name + ".bin"), "wb") as g:
                    g.write(data)
                f.write("%d %s one 312 bq=%#x\n" % (i, name, bq))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out8"))
