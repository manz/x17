"""Hundred-and-seventy-ninth round: whether 00000003 06000000 ..'s x03 00000003 06000000 .. 00224000 jumps, and where.

Program markers: silicon lands at 80980dac after 00000003 06000000 .. (q + 0x180, 940's field rule's target); x17
runs it as a Y load only.  00000003 0e080040 .. / 00000003 0cf40000 .., the same shape, do not jump on silicon.  Kit 178's ladder:
  low    [P, J - 8): s12 1, landing q = J - 8 - s9
  high   [J + 0xC, J + 0x200): s12 3, landing q = J + 0x200 - s9  (q + 0x180: s9 0x80)
The word at J = 0x400, slots ldi s3, #1; ldi s4, #1; the fall-through sets s12 <- 2.
Slots 0..4 = s3, s4, s9, s12, R3.  Read 20 bytes.
  p0, p1    p all 0 / all 1
  prog      p as x17 has it at 00000003 06000000 .. (silicon's at 00000016 01181848 ..: p0..p4, p6, p8..p10, p12..p14)

    python3 -I mk179.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk175 import jmp17  # noqa: E402

WORD = [0x00000003, 0x06000000, 0x10000000, 0x28200000, 0x00000000, 0x00224000]
PROG_P = (1, 2, 3, 4, 6, 8, 9, 10, 12, 13, 14)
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
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out179"))
