"""Forty-sixth round: two ALAC words in a decoder's state, and a write-latency pair.

From an ALAC decoder's state on silicon (all zeroed, then s3 0x10, s4 3, s8 0xFFFFF1, s9 0xA,
e2 0x2091, e4 0x10, e8 0x28, e9 0x10, e10 6, e15 0x10, R1 7; p0/p1/p2/p5/p7/p9/p10 set):
  w262_dec   2d0001c3 000001c8 0640c000 50000000 0000c820 a1702810 (silicon there: s3 -> 0, s4 -> 0,
             e9 kept; a kit with p all 0 gave s4 <- R5 + 1, e9 <- s11)
  w262_p0    the same state with p all clear (does the state or the p change it?)
  w26e_dec   1c800016 00048004 96000104 (silicon after it: s4 = 3)
The word, two nops, the sweep dump (312 bytes).
  x19e_2074  e1 = 0x7E5 and s4 = 0x11C0 (Y:0x7E0..0x7E7 0x5A5A); the x19 0085d039 42142000 01c20020
             00000000 (e1 <- 0x2E81), then at once 9c85d055 20838c00 (stores s4 at Y:[e1]).  If
             the x19's e1 lands late the store goes to Y:0x7E5.  Slots 0..7 = Y:0x7E0..0x7E7.
             18 bytes.

    python3 -I mk46.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk39", os.path.join(HERE, "mk39.py"))
M39 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M39)
SW, FL = M39.SW, M39.FL

W262 = [0x2D0001C3, 0x000001C8, 0x0640C000, 0x50000000, 0x0000C820, 0xA1702810]
W26E = [0x1C800016, 0x00048004, 0x96000104]
P_DEC = {1, 2, 5, 7, 9, 10}


def dec(word, ps, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + M39.zeros()
    w += K.asm("ldi s3, #0x10", "ldi s4, #3", "ldi s8, #-15", "ldi s9, #0xa")
    w += K.asm("lde e2, #0x2091", "lde e4, #0x10", "lde e8, #0x28", "lde e9, #0x10", "lde e10, #6", "lde e15, #0x10")
    w += K.asm("rimm R1, #7")
    w += K.asm(*["x18.pset p%d" % k if k in ps else "x18.pclr p%d" % k for k in range(1, 16)]) + [K.NOP, K.NOP]
    return w + word + [K.NOP, K.NOP] + list(FL.dump())


def latency():
    w = K.seeds() + K.asm("ldi s9, #0x5a5a")
    for a in range(0x7E0, 0x7E8):
        w += K.store(9, a) + [K.NOP]
    w += K.asm("ldi s4, #0x11c0", "lde e1, #0x7e5") + [K.NOP, K.NOP]
    w += [0x0085D039, 0x42142000, 0x01C20020, 0x00000000, 0x9C85D055, 0x20838C00] + [K.NOP, K.NOP]
    for k, a in enumerate(range(0x7E0, 0x7E8)):
        w += K.asm("lde e15, #%#x" % a) + [K.NOP] + K.asm("ldy s9, e15") + [K.NOP, K.NOP] + K.store(9, K.YOUT + k) + [K.NOP]
    return K.program(w)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("w262_dec", W262, P_DEC), ("w262_p0", W262, set()), ("w26e_dec", W26E, P_DEC)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for name, word, ps in files:
            i += 1
            K.write(out, name, dec(word, ps, i))
            f.write("%d %s one 312\n" % (i, name))
        i += 1
        with open(os.path.join(out, "x19e_2074.bin"), "wb") as g:
            g.write(latency())
        f.write("%d x19e_2074 one 18\n" % i)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out46"))
