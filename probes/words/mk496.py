"""Four-hundred-and-ninety-sixth round: what runs from mid-bundle, where c0000010 28b87f8d lands.

Kit 494: c0000010 28b87f8d's branch lands a run of words syllables back; ck101 / ck102 found no arrival at
the bundle starts 0005da4f ae700021 / 082294f4 92026100, which leaves 0x130E (yagu 082294f4 92026100's second
syllable; x17 reads a 7-syllable bundle from 92026100 and refuses it).  Kit 463's A / B frames,
p all 0, then the image's syllables 0x130E .. 0x1340 run from 0x130E, three nops, kit 476's
s9 <- e1 copy, the dump.  Relative jumps inside the span keep their targets.
  s130e_<f>: frames A / B.
Read 292 bytes.  Wipe first.

    IMAGE=mode0.x17i python3 -I mk496.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402
from words_image import syllables  # noqa: E402

IMAGE = os.environ.get("IMAGE", "/Users/manz/Projects/ipod/ipod-re/chikuma/build/sm1/apple/mode0.x17i")


def main(out):
    os.makedirs(out, exist_ok=True)
    img = syllables(IMAGE)
    span = [img[q] for q in range(0x130E, 0x1341)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, fr in enumerate("AB", 1):
            name = "s130e_%s" % fr
            K.write(out, name, mk463.kit(span + [K.NOP] * 3 + mk476.E1S9, fr == "B", 0))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out496"))
