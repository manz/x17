"""Five-hundred-and-thirtieth round: what AAC 0x40E and 0x1A7E put in A16.

Kit 529: 0x1C1F does s15 <- A16; mk99 / ck127: the route's s15 there is 2, so silicon's A16 is 2;
x17's last A16 write before it is 0x40E's bcc 20c00010 22d80000 (A16 <- 0), as 0x1A7E's
20200010 60449000 earlier.  Kit 463's frames (A / B, p 0 / 1), the word, two nops, 0x1C1F as the
A16 readout (s15 <- A16), kit 463's dump:
  <q>_<f>_<p>: q 040e, 1a7e, or none (0x1C1F alone: A16's residue).
Read 292 bytes.  Wipe first.

    python3 -I mk530.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk527  # noqa: E402

WORDS = [
    ("040e", [0x20C00010, 0x22D80000]),
    ("1a7e", [0x20200010, 0x60449000]),
    ("none", []),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%s_%s_%d" % (q, f, p), w, f == "B", p) for q, w in WORDS for f in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, b, p) in enumerate(rows, 1):
            K.write(out, name, mk463.kit(w + [K.NOP] * 2 + mk527.W1C1F, b, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out530"))
