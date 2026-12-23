"""Hundred-and-eighty-third round: the x03 190281e3 00180118 18012000 21800000 00004832 30324000 x17 traps on
(190281e3 00180118 .., right after 1402's sibling at 00000003 00300120 ..).  e_far: full readout with e3 0x5000, e4 0x1234 and
the other e as seeded, p prog (to split an e-pair rule at once).

lad_*: kit 178's increment ladder around it (word at J = 0x400, slots ldi s3, #1; ldi s4, #1,
fall-through s12 2; low ladder s12 1, landing J - 8 - s9; high ladder from J + 0xC, s12 3, landing
J + 0x200 - s9).  Slots s3, s4, s9, s12, R3.  Read 20 bytes.
full_*: kit 177's frame (seeds, p, the word, 12 nops, the 69-slot readout).  Read 276 bytes.
  *_p0, *_p1   p all 0 / all 1
  *_prog       p as x17 has it at 190281e3 00180118 .. (p0..p4, p6, p8..p10, p12..p14)

    python3 -I mk183.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk175 import jmp17  # noqa: E402
from mk177 import readout  # noqa: E402

WORD = [0x190281E3, 0x00180118, 0x18012000, 0x21800000, 0x00004832, 0x30324000]
PROG_P = (1, 2, 3, 4, 6, 8, 9, 10, 12, 13, 14)
J = 0x400
HI = J + 0x200
PS = (("p0", 0, ()), ("p1", 1, ()), ("prog", 0, PROG_P))


def p_lines(p, ps):
    return [*K.p_all(p), *["x18.pset p%d" % k for k in ps]]


def lad(p, ps):
    pre = ["ldi s3, #0", "ldi s4, #0", "ldi s9, #0", "ldi s12, #0", "ldi s14, #1", *p_lines(p, ps)]
    w = K.seeds() + K.asm(*pre) + [K.NOP, K.NOP]
    w += jmp17(J - len(w))
    inc = K.asm("alu s9, s9, s14, #0x1")[0]
    out = HI + 8
    w += [inc] * (J - 8 - len(w))
    w += K.asm("ldi s12, #1")
    w += jmp17(out - len(w))
    w += [K.NOP] * (J - len(w))
    w += WORD + K.asm("ldi s3, #1") + K.asm("ldi s4, #1") + K.asm("ldi s12, #2")
    w += jmp17(out - len(w))
    w += [K.NOP] * (J + 0xC - len(w))
    w += [inc] * (HI - len(w))
    w += K.asm("ldi s12, #3")
    w += jmp17(out - len(w))
    w += [K.NOP] * (out - len(w))
    return w + K.out_s(3, 0) + K.out_s(4, 1) + K.out_s(9, 2) + K.out_s(12, 3) + K.out_r(3, 4)


def full(p, ps, over=()):
    return K.seeds() + K.asm(*over, *p_lines(p, ps)) + [K.NOP, K.NOP] + WORD + [K.NOP] * 12 + readout()


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for name, p, ps in PS:
            i += 1
            K.write(out, "lad_" + name, lad(p, ps))
            f.write("%d lad_%s one 20\n" % (i, name))
        for name, p, ps in PS:
            i += 1
            K.write(out, "full_" + name, full(p, ps))
            f.write("%d full_%s one 276\n" % (i, name))
        K.write(out, "e_far", full(0, PROG_P, ("lde e3, #0x5000", "lde e4, #0x1234")))
        f.write("%d e_far one 276\n" % (i + 1))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out183"))
