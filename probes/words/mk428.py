"""Four-hundred-and-twenty-eighth round: AAC 0x10C4 and 0x10C6, and A12.

With 1576 the route matches silicon's checkpoints to 0x10C4 (ck38), but at 0x10C9's arrival
(ck40) silicon has A12 = 1 and x17 0.  Between them: 0x10C4 (rop), 0x10C5 (nop) and 0x10C6, an
x16 x17 reads as e4 <- 0x3FF and a jump.  Each word alone, census.py's _a frame, gen.py (A) and
shifted (B) seeds, p all 0 (0) and all 1 (1); 0x10C6's jump leaves to the dump only if not taken.
  QQQQ_S_P
Read 292 bytes.  Wipe first.

    python3 -I mk428.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk411  # noqa: E402

WORDS = [(0x10C4, [0x42ED6047]), (0x10C6, [0x00007FF6, 0x01180032, 0x80002400])]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, s, p), mk411.kit(w, s == "B", p)) for q, w in WORDS for s in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out428"))
