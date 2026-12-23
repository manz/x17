"""Four-hundred-and-ninety-seventh round: 082294f4 92026100 bundle and 00c00056 08046002 ...

c0000010 28b87f8d's branch lands mid-yagu at 0x130E, where silicon runs 92026100 0005da4f ae700021
40400688 as one bundle (mk90: 40400688 never starts a bundle, 2002552f 60638000 does); x17 then stops at
00c00056 08046002 40000000.  Kit 463's A / B frames, p all 0 / 1, then kit 476's
s9 <- e1 copy:
  130e_<f>_<p> / 134d_<f>_<p>: the word alone.
Read 292 bytes.  Wipe first.

    python3 -I mk497.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402

WORDS = [
    (0x130E, [0x92026100, 0x0005DA4F, 0xAE700021, 0x40400688]),
    (0x00C0005608046002, [0x00C00056, 0x08046002, 0x40000000]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, f, p), w, f == "B", p) for q, w in WORDS for f in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, b, p) in enumerate(rows, 1):
            K.write(out, name, mk463.kit(w + [K.NOP] + mk476.E1S9, b, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out497"))
