"""Hundred-and-seventy-third round: the exact landing q of 80000010 30f87c05's word 80000010 30f87c05 (1396).

Kit 172 on silicon: both slots ran, s9 stayed 0 (no pad, no catch-all, no fall-through tag), and the
readout completed: the word jumps somewhere kit 172 left untagged.  Here every q around it counts:
an increment ladder (alu s9, s9, s14, #0x1 with s14 = 1, the probe counter's add) fills
  low    [P, J - 8): ends in ldi s12, #1 and a jump to the readout   -> landing q = J - 8 - s9
  high   [J + 8, J + 0x800): ends in ldi s12, #3 and the same jump  -> landing q = J + 0x800 - s9
The word sits at J = 0x1400 with slots ldi s3, #1; ldi s4, #1; the fall-through sets s12 <- 2 and
jumps to the readout.  A landing in the frame's own prefix (q < P) reruns it and loops.
Readout: slots 0..3 = s3, s4, s9, s12.  16 bytes.  x17 (q + 0x14): s9 0x7EC, s12 3.
  p_prog   x17's p at 80000010 30f87c05 (p0, p2..p4, p6, p8..p10, p12..p14)

    python3 -I mk173.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W = [0x80000010, 0x30F87C05]
J = 0x1400
HI = J + 0x800
PROG_P = (2, 3, 4, 6, 8, 9, 10, 12, 13, 14)


def jmp17(off):
    """1248's mode 17: always to q + imm (16 bits), two slots."""
    assert 0 < off < 0x8000
    return [0x4000000B | 17 << 21 | off << 5, K.NOP, K.NOP]


def kit():
    pre = ["ldi s3, #0", "ldi s4, #0", "ldi s9, #0", "ldi s12, #0", "ldi s14, #1"]
    pre += [*K.p_all(0), *["x18.pset p%d" % k for k in PROG_P]]
    w = K.seeds() + K.asm(*pre) + [K.NOP, K.NOP]
    w += jmp17(J - len(w))
    inc = K.asm("alu s9, s9, s14, #0x1")[0]
    readout = HI + 8
    w += [inc] * (J - 8 - len(w))
    w += K.asm("ldi s12, #1")
    w += jmp17(readout - len(w))
    w += [K.NOP] * (J - len(w))
    w += W + K.asm("ldi s3, #1") + K.asm("ldi s4, #1") + K.asm("ldi s12, #2")
    w += jmp17(readout - len(w))
    w += [K.NOP] * (J + 8 - len(w))
    w += [inc] * (HI - len(w))
    w += K.asm("ldi s12, #3")
    w += jmp17(readout - len(w))
    w += [K.NOP] * (readout - len(w))
    return w + K.out_s(3, 0) + K.out_s(4, 1) + K.out_s(9, 2) + K.out_s(12, 3)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        K.write(out, "p_prog", kit())
        f.write("1 p_prog one 16\n")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out173"))
