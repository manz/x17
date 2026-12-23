"""Three-hundred-and-sixty-fourth round: where 100091d0 000081ff's branch (100091d0 000081ff) lands.

x17 lands it at q - 2 (S[8:0] = -1: -4, + 2 for its 4-syllable first slot, 1278); silicon's
e13 drops 0x22 between 0004e956 0118000d .. and 40002a69, as if the loop re-ran 80000015 a36ee900 (q - 4) each pass.  Frame:
seeds, p1 set; a jmp straight to the branch at Q 0x300; before it, q - 7 .. q - 2 each step
their own counter (s3 .. s8 += 1) and q - 1 clears p1 (plog fn 9), so one taken branch runs [landing, q - 1]
once, then the branch falls through.  Out s3 .. s8 (slots 0 .. 5): the first 1 marks the
landing (s3 = q - 7 .. s8 = q - 2); all 0 = no jump or a landing outside.
  r         the route's slots: 1c000019 10048141 00c40000 00010010 and 94000012 a0028512
            (94000012 a0028512).
  n         two nops as the slots.
Read 24 bytes.  Wipe first.

    python3 -I mk364.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

Q = 0x300
BRANCH = [0x100091D0, 0x000081FF]
SLOTS = {"r": [0x1C000019, 0x10048141, 0x00C40000, 0x00010010, 0x94000012, 0xA0028512],
         "n": [K.NOP, K.NOP]}


def kit(slots):
    w = K.seeds() + K.asm("ldi s13, #1", *["ldi s%d, #0" % k for k in range(3, 9)], "x18.pset p1") + [K.NOP]
    w += [0x4020000B | ((Q - len(w)) & 0xFFFF) << 5, K.NOP, K.NOP]
    tail = []
    for k in range(3, 9):
        tail += K.asm("alu s%d, s%d, s13, #14" % (k, k))
    tail += K.asm("plog p1, p0, p0, #0x9, #0xe")
    w += [K.NOP] * (Q - len(tail) - len(w)) + tail
    w += BRANCH + slots + [K.NOP] * 4
    for i, k in enumerate(range(3, 9)):
        w += K.out_s(k, i)
    return w + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, name in enumerate(SLOTS, 1):
            K.write(out, name, kit(SLOTS[name]))
            f.write("%d %s one 24\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out364"))
