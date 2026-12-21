"""Four-hundred-and-ninety-third round: does a jump right after AAC's 0x14C1 loop fire early?

Kit 492: the 3rd / 4th bundles after 0x14C7's taken jr do not run.  ck96 / ck99's stub at 0x14D1
(a jump into the probe) still recorded the loop one pass short, and 0x14D1 itself is a branch.
Kit 463's A frame, p all 0, e8 <- v, the image's 0x14C1..0x14CF, then:
  br_<v>:  br p0 +4 (two nop slots, a skipped nop), then a copy of 0x14A7 (A7 += 2).
  nop_<v>: the same with the br replaced by a nop (the control: v passes).
Passes = (A8 - 0x280) / 2.  If the br fires on the last taken pass, br_<v> gives v - 1.
v = 2, 3, 4.  Read 292 bytes.  Wipe first.

    python3 -I mk493.py [OUTDIR]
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


def body(jump):
    first = K.asm("br #0x0, #0x4") if jump else [K.NOP]
    return LOOP + first + [K.NOP] * 3 + WORD[0x14A7] + [K.NOP] * 3


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%s_%d" % (t, v), v, t == "br") for t in ("br", "nop") for v in (2, 3, 4)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, v, j) in enumerate(rows, 1):
            K.write(out, name, mk463.kit(K.asm("lde e8, #%#x" % v) + [K.NOP] + body(j), False, 0))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out493"))
