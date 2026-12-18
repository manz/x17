"""Hundredth round: is 9c034359 00080595 52000110 0000002c one bundle, or a pair plus a branch?

x17 runs the four words as one bundle with no effect.  The disassembler reads its last two as
`bcc #0, #0x2c` (52000110 0000002c).  Silicon never halts at the two bundles after it (as in a
delay shadow), and kit 99's file that ran it first ended in a halt-deadline yield, as after a taken
jump.  Markers: fifteen `x18.pset pK` bundles (4 syllables each, K = 1..15 in order) after the
word; the p's that come out set show which markers ran.
Each file: seeds, p all 0, the words, markers, slots 0..14 = p1..p15 (60 bytes).
  all4   the four words
  head2  9c034359 00080595 only
  bcc2   52000110 0000002c only

    python3 -I mk100.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

CASES = (("all4", [0x9C034359, 0x00080595, 0x52000110, 0x0000002C]), ("head2", [0x9C034359, 0x00080595]),
         ("bcc2", [0x52000110, 0x0000002C]))


def kit(words):
    w = K.seeds() + K.asm(*K.p_all(0)) + [K.NOP, K.NOP] + words
    w += K.asm(*["x18.pset p%d" % k for k in range(1, 16)]) + [K.NOP, K.NOP, K.NOP]
    for k in range(1, 16):
        w += K.out_p(k, k - 1)
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(CASES, 1):
            K.write(out, name, kit(words))
            f.write("%d %s one 60\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out100"))
