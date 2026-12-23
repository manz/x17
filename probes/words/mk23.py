"""Twenty-third round: a p10 counter's condition, lda A16 and p, and an x16 jump's landing.

mk22: ad0101d7 180020a5 c2010040 wrote s2 <- s1, e1 <- e1 - 1, A11 <- A11 + 1 and p10 <- 1 (e1
0x7F8 -> 0x7F7, under two seed sets).  Is p10 the new e1 != 0, like 1046's counter?
  wa_eV     seeds 0, e1 = V (1, 0, 0x8000), p all 0, the word, the sweep dump (312 bytes)
On silicon p4 clears across `lda A16, #0x4a` (42000946).  Do A16's bits hold p?
  a16_V     p all set, `lda A16, #V` (0x4a, 0, 0x7ffe, 0xffff), the sweep dump (312 bytes)
00008496 0b000006 00003c00 (an x16 jump x17 takes at +0x1E): Y:0x700 = 0x1111, the word at W, two
nops, Y:0x702 = 0x2222 at the fall-through, Y:0x704 = 0x3333 at W + 0x1E (both reached on a
fall-through; only 0x3333 if it jumps), then a halt.
  wb_pP     p all P; read 8 bytes

    python3 -I mk23.py [OUTDIR]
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

WA = [0xAD0101D7, 0x180020A5, 0xC2010040]
WB = [0x00008496, 0x0B000006, 0x00003C00]


def regs(pre, p, body, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(0)) + K.asm(*pre)
    return w + K.asm(*K.p_all(p)) + [K.NOP, K.NOP] + body + [K.NOP, K.NOP] + list(FL.dump())


def jump_file(p):
    w = K.seeds() + K.asm("ldi s9, #0x5a5a")
    for a in (0x701, 0x702, 0x703, 0x704, 0x705):
        w += K.store(9, a) + [K.NOP]
    w += K.asm("ldi s9, #0x1111") + K.store(9, 0x700) + [K.NOP] + K.asm(*K.p_all(p)) + [K.NOP, K.NOP]
    at = len(w)
    w += WB + [K.NOP, K.NOP] + K.asm("ldi s9, #0x2222") + K.store(9, 0x702) + [K.NOP]
    assert len(w) <= at + 0x1E
    w += [K.NOP] * (at + 0x1E - len(w))
    w += K.asm("ldi s9, #0x3333") + K.store(9, 0x704) + [K.NOP]
    return K.program(w)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("wa_e%x" % v, lambda i, v=v: regs(["lde e1, #%#x" % v], 0, WA, i), 312) for v in (1, 0, 0x8000)]
    files += [("0000000300300120_%x" % v, lambda i, v=v: regs([], 1, K.asm("lda A16, #%#x" % v), i), 312)
              for v in (0x4A, 0, 0x7FFE, 0xFFFF)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for name, make, n in files:
            i += 1
            K.write(out, name, make(i))
            f.write("%d %s one %d\n" % (i, name, n))
        for p in (0, 1):
            i += 1
            with open(os.path.join(out, "wb_p%d.bin" % p), "wb") as g:
                g.write(jump_file(p))
            f.write("%d wb_p%d one 8\n" % (i, p))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out23"))
