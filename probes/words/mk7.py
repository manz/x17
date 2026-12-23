"""Seventh round: which e bits move 0x3b3's jump (mk6: only the e group moved it, both of set 1's
and set 2's e values overshooting; mk5: +1 / +2 / +5 on every e did not).

Set 0 seeds, p14 alone; the landing is 0x4100 - s14 as mk3, the bundle's q is in INDEX.
  wjp14_all_BBBB   every e1..e15 XOR BBBB (0x40, 0x100, 0x400, 0x1000, 0x2000)
  wjp14_eK         only eK XOR 0x100 (K = 1..15)
All 312 bytes, one arm.

    python3 -I mk7.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk6", os.path.join(HERE, "mk6.py"))
M6 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M6)
M3, M2, MK, SW, FL = M6.M3, M6.M2, M6.MK, M6.SW, M6.FL


def e_lines(ks, x):
    return K.asm(*["lde e%d, #%#x" % (k, (0x1000 + 0x10 * k) ^ x) for k in ks])


def wjp14(extra, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(0)) + extra
    w += K.asm(*K.p_all(0)) + K.asm("x18.pset p14", "ldi s12, #0x111", "ldi s13, #1", "ldi s14, #0")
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
    files = [("wjp14_all_%04x" % b, e_lines(range(1, 16), b)) for b in (0x40, 0x100, 0x400, 0x1000, 0x2000)]
    files += [("wjp14_e%d" % k, e_lines([k], 0x100)) for k in range(1, 16)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for name, extra in files:
            i += 1
            bq, data = wjp14(extra, i)
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(data)
            f.write("%d %s one 312 bq=%#x\n" % (i, name, bq))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out7"))
