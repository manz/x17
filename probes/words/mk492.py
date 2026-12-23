"""Four-hundred-and-ninety-second round: how many bundles after 80000019 ffe80002 ..'s taken jr run.

ck96 / ck99's stub at c0000010 28b87f8d (the bundle after 10000012 a0020575) records one 00000003 00000002 .. pass short with a
mangled SEQ, as if it ran inside the loop's jump window.  Kit 463's A frame, p all 0, e8 <- v,
then the image's 00000003 00000002 .. / 80000019 ffe80002 .. / 18e00019 08028003 .. / 10000012 a0020575 and two counting markers:
  m3: a copy of 18e00019 08028003 .. (A12 -= 2) in the third bundle after 80000019 ffe80002 ..,
  m4: a copy of c0800019 09c28001 .. (A7 += 2) in the fourth.
  loop_<v>: v = 1 (no taken jr), 2, 3, 4.
With two delay bundles each marker runs once (on the fall-through): A12 0x2C0 - 2v - 2,
A7 0x272.  A third delay bundle adds (v - 1) to m3's count, a fourth to m4's.
Read 292 bytes.  Wipe first.

    python3 -I mk492.py [OUTDIR]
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
BODY = [x for q in (0x0000000300000002, 0x80000019FFE80002, 0x18E0001908028003, 0x10000012A0020575, 0x18E0001908028003, 0xC080001909C28001) for x in WORD[q]]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, v in enumerate((1, 2, 3, 4), 1):
            name = "loop_%d" % v
            K.write(out, name, mk463.kit(K.asm("lde e8, #%#x" % v) + [K.NOP] + BODY + [K.NOP] * 3, False, 0))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out492"))
