"""Sixth round: which register moves 0x3b3's jump.

mk4/mk5: target = q + w1[31:18] (290520f5 b60f7000) under seed set 0, + 1 under set 1, far off under set 2;
+1 / +2 / +5 on every s, e, A or R changed nothing (mk5's bundle q moved with the bump lines;
corrected, every file landed at q + 0x16B4).  So the source is in high bits, or elsewhere.
  wjp14_GRP_J   set 0 seeds, then group GRP (s, e, A, R) reloaded with seed set J's values (1, 2),
               p14 alone.  INDEX gives the bundle's q; the landing is 0x4100 - s14 as mk3.
All 312 bytes, one arm.

    python3 -I mk6.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk5", os.path.join(HERE, "mk5.py"))
M5 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M5)
M3, M2, MK, SW, FL = M5.M3, M5.M2, M5.MK, M5.SW, M5.FL


def group(grp, j):
    """fields.py's seed set j, only group grp's lines."""
    rnd = FL._lcg(j)
    lines = []
    for k in range(1, 16):
        if j == 1:
            s, e, a, r = 0x351 * k - 0x2000, 0x2000 + 0x31 * k, 0x400 + 0x27 * k, 0x5000 + 0x103 * k
        else:
            s, e, a, r = (next(rnd) & 0xFFFF for _ in range(4))
            s = s - 0x10000 if s & 0x8000 else s
        lines.append({"s": "ldi s%d, #%d" % (k, s), "e": "lde e%d, #%#x" % (k, e & 0xFFFF),
                      "A": "lda A%d, #%#x" % (k, a & 0xFFFF), "R": "rimm R%d, #%#x" % (k, r & 0xFFFF)}[grp])
    return K.asm(*lines)


def wjp14(grp, j, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(0)) + group(grp, j)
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
    with open(os.path.join(out, "INDEX"), "w") as f:
        for j in (1, 2):
            for grp in ("s", "e", "A", "R"):
                i += 1
                bq, data = wjp14(grp, j, i)
                with open(os.path.join(out, "wjp14_%s_%d.bin" % (grp, j)), "wb") as g:
                    g.write(data)
                f.write("%d wjp14_%s_%d one 312 bq=%#x\n" % (i, grp, j, bq))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out6"))
