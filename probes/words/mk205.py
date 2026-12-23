"""Two-hundred-and-fifth round: a run of words, ldi s1 #0x64; ptst p5 (549a096d); br p5 +0x25.

fp19: packet 0's 406cc0a7 loop never reaches 00000380 ccc80000 .. (14012808's target), and pass 2 has s1 0 / p5 0.
x17 with 14012808 not taken runs 84a00013 23ac6102.., where 00200014 b2e40f02 writes s1 <- 0.  Kit 194 had 549a096d set p5
alone; does the br right after it see that p5?  Each file: seeds, p, the sequence, then the
fall-through sets s12 2 and the br target (br q + 0x25) sets s12 3, both then the 69-slot readout
(kit 177's: s12 is slot 11, s1 slot 1, p5 slot 58).  Read 276 bytes.  prog: p0..p4, p6, p8, p10,
p12..p14 (p5 clear, as at the loop's first pass).
  seq        ldi; ptst; br, p prog
  seq_p5     ldi; ptst; br, p prog and p5
  gap        ldi; ptst; nop; br, p prog
  no_ldi     ptst; br, p prog (s1 the seed 0x123)

    python3 -I mk205.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk180  # noqa: E402
from mk175 import jmp17  # noqa: E402
from mk177 import readout  # noqa: E402

LDI, PTST, BR = 0xF2200C8B, 0x549A096D, 0x14012808
PROG_P = (1, 2, 3, 4, 6, 8, 10, 12, 13, 14)
OUT = 0x100


def frame(seq, ps):
    w = K.seeds() + K.asm("ldi s12, #0", *mk180.p_lines(0, ps)) + [K.NOP, K.NOP]
    w += seq
    br = len(w) - 1
    w += [K.NOP, K.NOP] + K.asm("ldi s12, #2")
    w += jmp17(OUT - len(w))
    w += [K.NOP] * (br + 0x25 - len(w)) + K.asm("ldi s12, #3")
    w += jmp17(OUT - len(w))
    assert len(w) <= OUT
    return w + [K.NOP] * (OUT - len(w)) + readout()


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("seq", frame([LDI, PTST, BR], PROG_P)),
        ("seq_p5", frame([LDI, PTST, BR], PROG_P + (5,))),
        ("gap", frame([LDI, PTST, K.NOP, BR], PROG_P)),
        ("no_ldi", frame([PTST, BR], PROG_P)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out205"))
