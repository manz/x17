"""Three-hundred-and-fortieth round: 609e1017 00000d32 .., the form x17 refuses after 4c05d966.

With 1494 / 1495 (and 10808017 20000000 .. / 00000017 96330060 ..'s jumps, kit 339) x17 runs 0xEA6 -> 0xC8B -> .. -> 0xEA6
-> 0xEAB as silicon's counters do and stops at 609e1017 00000d32 .. (609e1017 00000d32 6001e004, UnknownForm).
The word alone in census.py's frame: seed set A / B, p all 0 / 1, dump halves _a (292 bytes) and
_b (16 bytes); single-pK files (oK: p all 0 but pK, xK: p all 1 but pK; _a, A seeds) for the
case it jumps on one side.  No marker 0x5A5 = it jumped.  Wipe first.

    python3 -I mk340.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
sys.path.insert(0, HERE)
from mk337 import frame  # noqa: E402

WORDS = {0x609E101700000D32: [0x609E1017, 0x00000D32, 0x6001E004]}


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
            for k in range(1, 16):
                for tag, preset in (("o", (0, (k,))), ("x", (1, (k,)))):
                    name = "%s%d_%x" % (tag, k, q)
                    words, slots = frame(word, preset)
                    K.write(out, name, words)
                    i += 1
                    f.write("%d %s one %d\n" % (i, name, 4 * slots))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out340"))
