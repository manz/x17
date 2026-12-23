"""Hundred-and-seventy-eighth round: where 00000016 01181848 ..'s 00000016 01181848 80012800 jumps (1399).

Program markers: silicon runs 00000016 01181848 .., never 0000000f a0202828..422800a7, and lands at 60156610 4014012a (q + 0x94).  Kit 177's
12-nop sled hid any jump.  Kit 173's increment ladder (alu s9, s9, s14, #0x1, s14 = 1) around it:
  low    [P, J - 8): s12 1, landing q = J - 8 - s9
  high   [J + 0xC, J + 0x200): s12 3, landing q = J + 0x200 - s9  (q + 0x94: s9 0x16C)
The word at J = 0x400, slots ldi s3, #1; ldi s4, #1; the fall-through sets s12 <- 2.
Slots 0..4 = s3, s4, s9, s12, R3 (1398: 0).  Read 20 bytes.
  p0, p1    p all 0 / all 1
  prog      p as x17 has it at 00000016 01181848 .. (p0..p4, p6, p8, p10, p12..p14)

    python3 -I mk178.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk175 import jmp17  # noqa: E402

WORD = [0x00000016, 0x01181848, 0x80012800]
PROG_P = (1, 2, 3, 4, 6, 8, 10, 12, 13, 14)
J = 0x400
HI = J + 0x200
CASES = (("p0", 0, ()), ("p1", 1, ()), ("prog", 0, PROG_P))


def kit(p, ps):
    pre = ["ldi s3, #0", "ldi s4, #0", "ldi s9, #0", "ldi s12, #0", "ldi s14, #1"]
    pre += [*K.p_all(p), *["x18.pset p%d" % k for k in ps]]
    w = K.seeds() + K.asm(*pre) + [K.NOP, K.NOP]
    w += jmp17(J - len(w))
    inc = K.asm("alu s9, s9, s14, #0x1")[0]
    readout = HI + 8
    w += [inc] * (J - 8 - len(w))
    w += K.asm("ldi s12, #1")
    w += jmp17(readout - len(w))
    w += [K.NOP] * (J - len(w))
    w += WORD + K.asm("ldi s3, #1") + K.asm("ldi s4, #1") + K.asm("ldi s12, #2")
    w += jmp17(readout - len(w))
    w += [K.NOP] * (J + 0xC - len(w))
    w += [inc] * (HI - len(w))
    w += K.asm("ldi s12, #3")
    w += jmp17(readout - len(w))
    w += [K.NOP] * (readout - len(w))
    return w + K.out_s(3, 0) + K.out_s(4, 1) + K.out_s(9, 2) + K.out_s(12, 3) + K.out_r(3, 4)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, p, ps) in enumerate(CASES, 1):
            K.write(out, name, kit(p, ps))
            f.write("%d %s one 20\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out178"))
