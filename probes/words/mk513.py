"""Five-hundred-and-thirteenth round: 30003004 00000502 .., 001ff820 00000020 .., 00000062 00000040 ...

After 1652 x17 matches silicon at 00c00056 08046002 .. (ck104) but not at 06c00056 00856000 .. (ck103); between them
run 30003004 00000502 .., 001ff820 00000020 .., 00000062 00000040 .. (generic decodes) and 00000036 16664000 .. (kit 499).  Kit 463's A / B frames, p all 0 / 1, then kit 476's
s9 <- e1 copy:
  1350 / 1356 / 135d _<f>_<p>: the word alone.
Read 292 bytes.  Wipe first.

    python3 -I mk513.py [OUTDIR]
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
    (0x3000300400000502, [0x30003004, 0x00000502, 0x00180000, 0x0000000C, 0x00082828, 0x01404000]),
    (0x001FF82000000020, [0x001FF820, 0x00000020, 0x00300194, 0x00400080, 0x0012E080, 0x06000032, 0x0060507A]),
    (0x0000006200000040, [0x00000062, 0x00000040, 0x00180000, 0x0200000C, 0x1C08283A, 0x80024AA0]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, f, p), w, f == "B", p) for q, w in WORDS for f in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, b, p) in enumerate(rows, 1):
            K.write(out, name, mk463.kit(w + [K.NOP] + mk476.E1S9, b, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out513"))
