"""Hundred-and-nineteenth round: 1348's jump - three delay slots, or an earlier landing?

a0200017 60300002 80202004 jumps to q + 0xA (1016: q + 4 * S1[3:0] + h[31:30]) after delay slots;
in a longer program the bundle at q + 7 (after slots at q + 3 and q + 5) ran too (kit 118).  Here
every syllable after the word is a one-syllable `alu s3, s3, sK, #14` adding a distinct bit:
q + 3 .. q + 9 add 1, 2, 4, .. 0x40 (s5 .. s11 preset to them), and q + 0xA .. q + 0x11 add 1 to s15
(s12 = 1).  s3 shows which of q + 3 .. q + 9 ran (two slots and a landing at q + 0xA: 3; three
slots: 7; a landing at q + 9 after two slots: 0x43); s15 counts from the landing on (8).
Slots 0 / 1 = s3, s15.  Read 8 bytes.
  seq   R1 = 2, p all 0

    python3 -I mk119.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORD = [0xA0200017, 0x60300002, 0x80202004]


def kit():
    pre = ["ldi s%d, #%#x" % (5 + i, 1 << i) for i in range(7)] + ["ldi s3, #0", "ldi s12, #1", "ldi s15, #0", "rimm R1, #2"]
    w = K.seeds() + K.asm(*K.p_all(0), *pre) + [K.NOP, K.NOP]
    w += WORD
    for i in range(7):
        w += K.asm("alu s3, s3, s%d, #14" % (5 + i))
    w += K.asm(*["alu s15, s15, s12, #14"] * 8) + [K.NOP, K.NOP]
    return w + K.out_s(3, 0) + K.out_s(15, 1)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        K.write(out, "seq", kit())
        f.write("1 seq one 8\n")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out119"))
