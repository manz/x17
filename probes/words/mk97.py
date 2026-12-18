"""Ninety-seventh round: where does 80000010 30f87c05 go?

0x10 with a class-001 second (x17 refuses it; its disassembly reads bcc #0, #5, an always-taken
jump to about q + 0x14).  Kit 89 hung in every frame, as a jump into its own dump would.  Layout:
the word at kit q J, two nops, s11 <- 0xF (fall-through only), then a ladder of ldi s1..s10, #1
on consecutive one-syllable bundles from J + 0xE, then the readout: slots 0..10 = s11, s1..s10.
A landing at rung k (J + 0xD + k) sets s<k>..s10, so the lowest set s names it; s11 = 0xF with
every rung set means it fell through.  Seeds, p all 0, s1..s11 = 0.  44 bytes.

    python3 -I mk97.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W = [0x80000010, 0x30F87C05]


def kit():
    w = K.seeds() + K.asm(*K.p_all(0)) + K.asm(*["ldi s%d, #0" % k for k in range(1, 12)]) + [K.NOP, K.NOP]
    j = len(w)
    w += W + [K.NOP, K.NOP] + K.asm("ldi s11, #0xf")
    rungs = K.asm(*["ldi s%d, #1" % k for k in range(1, 11)])
    assert len(rungs) == 10, len(rungs)
    assert len(w) <= j + 0xE, hex(len(w) - j)
    w += [K.NOP] * (j + 0xE - len(w)) + rungs
    w += [K.NOP] + K.out_s(11, 0)
    for k in range(1, 11):
        w += K.out_s(k, k)
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    K.write(out, "ladder", kit())
    with open(os.path.join(out, "INDEX"), "w") as f:
        f.write("1 ladder one 44\n")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out97"))
