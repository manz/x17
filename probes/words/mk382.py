"""Three-hundred-and-eighty-second round: 0c01b808's delay-slot words alone.

ck15: on the 0c01b808-jump path silicon has R2 = 0 at 8014206b where x17's a4000010 aa46000c (a4000010 aa46000c, in
0c01b808's delay slots) writes R2 <- e5.  a4000010 aa46000c and 410002aa alone, census.py's _a frame: gen.py (A) seeds
with p all 0 and all 1, shifted (B) seeds with p all 0.  PRED.txt alongside holds x17's rows.
  QQQQ_S_P  word at 0xQQQQ, seeds S, p all P.
Read 292 bytes.  Wipe first.

    python3 -I mk375.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

WORDS = [
    (0xA4000010AA46000C, [0xA4000010, 0xAA46000C], 1),
    (0x410002AA, [0x410002AA], 1),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for q, word, part in WORDS:
            for shift, tag, p in ((False, "A", 0), (False, "A", 1), (True, "B", 0)):
                i += 1
                words, _ = C.kit(word, shift, p, "a")
                name = "%04x_%s_%d" % (q, tag, p)
                K.write(out, name, words)
                f.write("%d %s one 292\n" % (i, name))

if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out382"))
