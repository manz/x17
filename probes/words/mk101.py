"""Hundred-and-first round: where does the 9c034359 00080595 52000110 0000002c bundle land?

x19 classes (0, 2, 0), unmeasured; x17 runs it as a no-op.  In kit 100 the four words (and the
last two alone) skipped the marker ladder and the readout, as a taken jump would.  Here every
result cell Y:0x700 + i (i = 0..63) is first filled with 0x5A5; then the words; then 64 blocks,
block i storing 0x123 into Y:0x700 + i (lde e1 + st pair + nop, 5 syllables each); then p1..p15
into Y:0x740 + 2k.  The first 0x123 cell is where execution went on (delay slots included).
Read 128 bytes from Y:0x700 (cells), and p's at Y:0x740.. (60 bytes) if the run gets there.
  all4    the four words
  bcc2    52000110 0000002c only
  none    no word (all 64 cells 0x123)

    python3 -I mk101.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

CASES = (("all4", [0x9C034359, 0x00080595, 0x52000110, 0x0000002C]), ("bcc2", [0x52000110, 0x0000002C]), ("none", []))
N = 64


def kit(words):
    w = K.seeds() + K.asm(*K.p_all(0)) + K.asm("ldi s2, #0x5a5", "ldi s1, #0x123")
    for i in range(N):
        w += K.store(2, K.YOUT + i) + [K.NOP]
    w += [K.NOP, K.NOP] + words
    for i in range(N):
        w += K.store(1, K.YOUT + i) + [K.NOP]
    w += [K.NOP, K.NOP]
    for k in range(1, 16):
        w += K.out_p(k, 0x20 + k - 1)
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(CASES, 1):
            K.write(out, name, kit(words))
            f.write("%d %s one 188\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out101"))
