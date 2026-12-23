"""Can one x02 load, step a counter R, test it into p, and add in its third slot?

Base: 936's mode-1 word (00000002 00000008 .. shape), p<w2[16:13]> = p3 <- R<w5[25:22]> = R2 != 0, measured with
A fn w2[26:22] = 26 and R 0 / 1 only.  Pieces added to it:
  R slot   w5[27:26] = 01, w5[11] = 1 (AGU10), fn w1[10:7] = 5 (y - 1): R2 <- R2 - 1
           (dest w3[22:19] = 2).  With R2 = 1, p3 = 1 means p read R2 before the step, 0 after.
  A slot   A4 <- agu_xr(fn, A4, R2): dest w2[21:17] = 4, src w3[4:0] = 4; fn 26 (936's) or 0 (x + 1)
  X load   s13 <- X:[A<4 w1[2:0] + h[31:30]>] = X:[A4] (w5[1] = 1, w1[2:0] = 1); X:[A4] = 0x5A5
  3rd slot s9 <- s5 + s6 (code h[10:5] = 0x0E, a w4[25:22] = 5, b w4[29:26] = 6,
           dest {w5[1:0], w4[31:30]} = {10, 01})
Files (seeds, X:[A4] = 0x5A5, R2 = N, p3 preset Q (0 unless _q1), the word, two nops, the sweep
dump; 304 bytes):
  c_RN          the base word alone
  r_RN          + R slot
  a_fF_RN       + A slot with fn F
  x_R1, t_R1    + X load / + third slot
  all_fF_RN     everything, and all_fF_RN_q1 with p3 preset 1

    python3 -I mk.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("sweep_mk", os.path.join(HERE, "..", "sweep", "mk.py"))
SW = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(SW)

BASE = [0x00000002, 0x00000008, 0x06806000, 0x18000000, 0x0000C868, 0x30821000]


def word(r_slot=False, a_fn=None, x_load=False, third=False):
    w = list(BASE)
    if r_slot:
        w[1] |= 5 << 7
        w[3] |= 2 << 19
        w[5] |= 1 << 26 | 1 << 11
    if a_fn is not None:
        w[2] = (w[2] & ~(0x1F << 22)) | a_fn << 22 | 4 << 17
        w[3] |= 4
    if x_load:
        w[1] |= 1
        w[5] |= 1 << 1
    if third:
        w[0] |= 0x0E << 5
        w[4] |= 5 << 22 | 6 << 26 | 1 << 30
        w[5] |= 2
    return w


def probe(bundle, n, q, index):
    pre = K.asm("ldi s15, #0x5a5", "stx A4, s15", "ldi s15, #0xf23", "rimm R2, #%#x" % n)
    pre += K.asm("x18.pset p3" if q else "x18.pclr p3")
    return (SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + K.seeds() + pre + [K.NOP, K.NOP]
            + bundle + [K.NOP, K.NOP] + SW.dump())


def file_list():
    out = []
    for n in (0, 1, 2):
        out.append(("c_R%d" % n, word(), n, 0))
        out.append(("r_R%d" % n, word(r_slot=True), n, 0))
    for f in (0, 26):
        for n in (0, 1):
            out.append(("a_f%d_R%d" % (f, n), word(a_fn=f), n, 0))
    out.append(("x_R1", word(x_load=True), 1, 0))
    out.append(("t_R1", word(third=True), 1, 0))
    for f in (0, 26):
        for n in (0, 1, 2):
            full = word(r_slot=True, a_fn=f, x_load=True, third=True)
            out.append(("all_f%d_R%d" % (f, n), full, n, 0))
            out.append(("all_f%d_R%d_q1" % (f, n), full, n, 1))
    return out


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, n, q) in enumerate(file_list(), 1):
            K.write(out, name, probe(w, n, q, i))
            f.write("%d %s R2=%d p3=%d %s\n" % (i, name, n, q, " ".join("%08x" % x for x in w)))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out"))
