"""Three-hundred-and-thirty-sixth round: 10808017 20000000 .. and 00000017 96330060 .., the two forms x17 refuses next.

With 1493 x17 follows silicon through 0xCB3 -> 0x16E6 and stops at 10808017 20000000 .. (10808017 20000000
417e4611, UnknownForm); silicon's next counted point is 00000017 96330060 41794408,
also refused.  Each word alone in census.py's frame: seed set A (gen.py) / B (shifted), p all
0 / 1, dump halves _a (73 slots, 292 bytes) and _b (4 slots, 16 bytes).  No marker 0x5A5 =
the word jumped.  x17 has no prediction (it refuses both).

    python3 -I mk336.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

WORDS = {0x1080801720000000: [0x10808017, 0x20000000, 0x417E4611], 0x0000001796330060: [0x00000017, 0x96330060, 0x41794408]}


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for q, word in WORDS.items():
            for shift in (0, 1):
                for p in (0, 1):
                    for half in ("a", "b"):
                        name = "w%04x_%s_%d_%s" % (q, "AB"[shift], p, half)
                        words, slots = C.kit(word, shift, p, half)
                        K.write(out, name, words)
                        i += 1
                        f.write("%d %s one %d\n" % (i, name, 4 * slots))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out336"))
