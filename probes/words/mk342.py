"""Three-hundred-and-forty-second round: 00000003 07880000 .., the form x17 refuses after 609e1017 00000d32 ...

With 1498 (609e1017 00000d32 ..'s e4 / R1 <- R12 + 0x13C2, p6 clear) x17 runs on to 00000003 07880000 .. (00000003 07880000
1dc90000 20200000 0000c838 31a18020, UnknownForm).
The word alone in census.py's frame: seed set A / B, p all 0 / 1, dump halves _a (292 bytes) and
_b (16 bytes); single-pK files (oK: p all 0 but pK, xK: p all 1 but pK; _a, A seeds) for the
case it jumps on one side.  No marker 0x5A5 = it jumped.  Wipe first.

    python3 -I mk342.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
sys.path.insert(0, HERE)
from mk337 import frame  # noqa: E402

WORDS = {0x0000000307880000: [0x00000003, 0x07880000, 0x1DC90000, 0x20200000, 0x0000C838, 0x31A18020]}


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
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out342"))
