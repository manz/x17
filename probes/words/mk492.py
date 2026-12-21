"""Four-hundred-and-ninety-second round: how many bundles after AAC 0x14C7's taken jr run.

ck96 / ck99's stub at 0x14D1 (the bundle after 0x14CF) records one 0x14C1 pass short with a
mangled SEQ, as if it ran inside the loop's jump window.  Kit 463's A frame, p all 0, e8 <- v,
then the image's 0x14C1 / 0x14C7 / 0x14CB / 0x14CF and two counting markers:
  m3: a copy of 0x14CB (A12 -= 2) in the third bundle after 0x14C7,
  m4: a copy of 0x14A7 (A7 += 2) in the fourth.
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
BODY = [x for q in (0x14C1, 0x14C7, 0x14CB, 0x14CF, 0x14CB, 0x14A7) for x in WORD[q]]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, v in enumerate((1, 2, 3, 4), 1):
            name = "loop_%d" % v
            K.write(out, name, mk463.kit(K.asm("lde e8, #%#x" % v) + [K.NOP] + BODY + [K.NOP] * 3, False, 0))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out492"))
