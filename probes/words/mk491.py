"""Four-hundred-and-ninety-first round: how many passes AAC's 0x14C1..0x14CF loop makes.

ck96's 0x14D1 slot (partly overwritten) has A4, A8, A10 and A12 each one pass short of x17's
256 passes from e8 = 0x100 (0x14C1: e8 -= 1, A8 += 2, p7 <- new e8 > 0 per 1636; 0x14C7: A4 <-
A10 + 1, jr p7 to 0x14C1; 0x14CB: A12 -= 2; 0x14CF: A10 <- A4 + 1).  Kit 463's A frame, p all 0:
  loop_<v>: e8 <- v, then the image's 0x14C1..0x14CF, nops, the dump.  v = 1, 2, 3, 0x10, 0x100.
Passes = (A8 - 0x280) / 2.  Read 292 bytes.  Wipe first.

    python3 -I mk491.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk475  # noqa: E402

WORD = dict(mk475.WORDS)
LOOP = [x for q in (0x14C1, 0x14C7, 0x14CB, 0x14CF) for x in WORD[q]]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, v in enumerate((1, 2, 3, 0x10, 0x100), 1):
            name = "loop_%04x" % v
            K.write(out, name, mk463.kit(K.asm("lde e8, #%#x" % v) + [K.NOP] + LOOP + [K.NOP] * 3, False, 0))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out491"))
