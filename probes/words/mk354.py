"""Three-hundred-and-fifty-fourth round: AAC 0x18D6's (80a00010 a80a0000) loop body.

Kit 353: it left every frame after letting some following code run; kit 351's m frame stored
only its first out, and 353's k frames read e1 = 0x702 (out_s's own e1: the out sequence ran
twice).  Read as a repeat: after the word, block i (i = 0 .. 15) is `alu s9, s9, s12, #14`
(s9 += 1) then a direct store of s9 to result slot i (lde e1 + st.y + wr, 5 syllables per
block, block i at q + 2 + 5 i).  Zero seeds, s12 = 1, s9 = 0, s5 = V, p all 0, then the word.
A block outside the body stays unwritten; inside, it holds s9 from its last pass (order and
pass count fall out).  Then x17.halt.
  r_V       s5 = V (0, 1, 8, 0x40).
  t_V       the same, one nop before the word (one syllable later).
Read 64 bytes (low halfword of slots 0 .. 15).  Wipe first.

    python3 -I mk354.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk330 import zero_seeds  # noqa: E402

WORD = [0x80A00010, 0xA80A0000]


def kit(s5, pad):
    w = zero_seeds() + K.asm(*K.p_all(0), "ldi s12, #1", "ldi s9, #0", "ldi s5, #%d" % s5)
    w += [K.NOP] * (3 + pad) + WORD
    for i in range(16):
        w += K.asm("alu s9, s9, s12, #14") + K.store(9, K.YOUT + 2 * i)
    return w + [K.NOP] + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for pad in (0, 1):
            for v in (0, 1, 8, 0x40):
                i += 1
                name = "%s_%x" % ("t" if pad else "r", v)
                K.write(out, name, kit(v, pad))
                f.write("%d %s one 64\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out354"))
