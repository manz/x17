"""Four-hundred-and-ninety-first round: how many passes a run of words loop makes.

ck96's c0000010 28b87f8d slot (partly overwritten) has A4, A8, A10 and A12 each one pass short of x17's
256 passes from e8 = 0x100 (00000003 00000002 ..: e8 -= 1, A8 += 2, p7 <- new e8 > 0 per 1636; 80000019 ffe80002 ..: A4 <-
A10 + 1, jr p7 to 00000003 00000002 ..; 18e00019 08028003 ..: A12 -= 2; 10000012 a0020575: A10 <- A4 + 1).  Kit 463's A frame, p all 0:
  loop_<v>: e8 <- v, then the image's 00000003 00000002 ....10000012 a0020575, nops, the dump.  v = 1, 2, 3, 0x10, 0x100.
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
LOOP = [x for q in (0x0000000300000002, 0x80000019FFE80002, 0x18E0001908028003, 0x10000012A0020575) for x in WORD[q]]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, v in enumerate((1, 2, 3, 0x10, 0x100), 1):
            name = "loop_%04x" % v
            K.write(out, name, mk463.kit(K.asm("lde e8, #%#x" % v) + [K.NOP] + LOOP + [K.NOP] * 3, False, 0))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out491"))
