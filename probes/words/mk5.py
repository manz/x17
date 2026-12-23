"""Fifth round for mk.py's words.

mk4: 0x3b3's x19 (p14) jumps relative: from the bundle's q, +0x16B4 = w1[31:18] with seed set 0
at three q's, +0x16B5 with set 1, and set 2 overshot the sled.  So something from a register adds
to w1[31:18]: 0 under set 0, 1 under set 1.  Set 0's e and A seeds are multiples of 0x10.
  wjp14_GRP_K   set 0 seeds, then every register of group GRP (s, e, A, R) plus K (1, 2, 5),
               p14 alone, the bundle at q 0xA4: landed at 0x4100 - s14 as mk3.  The group whose
               +K moves the landing by K (or a multiple) holds the source; later rounds narrow it.

mk4's 0x1cf / 0x13e files ran, but Y:0x3E00 read back 0 after a store of 0x8123 / 0x0123: it is
not writable Y.  mk2's prep (store at Y:0x7F8, then lde e1 / lde e3 = 0x7F8) is used again, now
with mk4's clean tail (mk2's hang was the cut halt, not the lde).
  w1cf_sJ, w1cf_s5_sJ, w1cf_k3_sJ, w13e_sJ  Y:0x7F8 = 0x8123; w13e_lo_sJ Y:0x7F8 = 0x0123.
  Slot 76 = Y:0x7F8 afterwards.
All 312 bytes, one arm.

    python3 -I mk5.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk4", os.path.join(HERE, "mk4.py"))
M4 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M4)
M3, M2, MK, SW, FL = M4.M3, M4.M2, M4.MK, M4.SW, M4.FL


def bump(grp, k):
    lines = []
    for r in range(1, 16):
        if grp == "s":
            if r in (12, 13, 14):
                continue
            lines.append("ldi s%d, #%d" % (r, 0x100 * r + 0x23 + k))
        elif grp == "e":
            lines.append("lde e%d, #%#x" % (r, 0x1000 + 0x10 * r + k))
        elif grp == "A":
            lines.append("lda A%d, #%#x" % (r, 0x200 + 0x10 * r + k))
        else:
            lines.append("rimm R%d, #%#x" % (r, 0x3000 + r + k))
    return K.asm(*lines)


def wjp14(grp, k, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(0)) + bump(grp, k)
    w += K.asm(*K.p_all(0)) + K.asm("x18.pset p14", "ldi s12, #0x111", "ldi s13, #1", "ldi s14, #0")
    w += [K.NOP, K.NOP] + MK.WORDS["wjp14"] + [K.NOP, K.NOP] + K.asm("ldi s12, #0x777")
    tail = list(FL.dump()) + MK.readback() + K.asm("x17.halt")
    w += tail
    q = dict(enumerate(w))
    for i in range(len(w) + 8, M3.SLED_HI):
        q[i] = M2.SLED_ALU
    for i, x in enumerate(tail):
        q[M3.SLED_HI + i] = x
    return K.lanes_bin(q)


def ywords(word, v, j, index):
    return (SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(j)) + M2.yprep(v, j)
            + K.asm(*K.p_all(1)) + [K.NOP, K.NOP] + word + [K.NOP, K.NOP] + list(FL.dump()) + MK.readback())


def main(out):
    os.makedirs(out, exist_ok=True)
    i = 0
    with open(os.path.join(out, "INDEX"), "w") as f:
        for grp in ("s", "e", "A", "R"):
            for k in (1, 2, 5):
                i += 1
                with open(os.path.join(out, "wjp14_%s_%d.bin" % (grp, k)), "wb") as g:
                    g.write(wjp14(grp, k, i))
                f.write("%d wjp14_%s_%d one 312\n" % (i, grp, k))
        for name, v in (("w40000228", 0x8123), ("w40000228_s5", 0x8123), ("w40000228_k3", 0x8123), ("wb416a02b", 0x8123),
                        ("wb416a02b_lo", 0x0123)):
            for j in (0, 1):
                i += 1
                K.write(out, "%s_s%d" % (name, j), ywords(MK.WORDS[name.replace("_lo", "")], v, j, i))
                f.write("%d %s_s%d one 312\n" % (i, name, j))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out5"))
