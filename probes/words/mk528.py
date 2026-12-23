"""Five-hundred-and-twenty-eighth round: a run of words, the words before 9c05d455 2be39990's s15 store.

ck127: silicon's s15 is 2 at 4405d186 where x17 has 0; kit 527: 43e00019 08010000 .. leaves s15 as it was in the
kit (0), not its AGU value.  The four 07c00012 words between them, each alone in kit 463's
frames (A / B, p 0 / 1), then kit 463's dump.
Read 292 bytes.  Wipe first.

    python3 -I mk528.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402

WORDS = [
    (0x07C0001224080000, [0x07C00012, 0x24080000]),
    (0x07C0001228080018, [0x07C00012, 0x28080018]),
    (0x07C0001222080030, [0x07C00012, 0x22080030]),
    (0x07C000122608000801, [0x07C00012, 0x26080008]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, f, p), w, f == "B", p) for q, w in WORDS for f in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, b, p) in enumerate(rows, 1):
            K.write(out, name, mk463.kit(w, b, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out528"))
