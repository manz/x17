"""Five-hundred-and-thirty-second round: do 20c00010 22d80000 and 20200010 60449000 write A16 at all?

mk100: the route's A16 is already 2 at 43a00012 32080010, after 20c00010 22d80000, whose x17 decode is A16 <- #h[20:5] = 0;
kit 530 left A16's residue 0, so "writes 0" and "writes nothing" looked alike.  Kit 463's frames
(A / B, p 0 / 1), A16 <- 0x55, two nops, the word, two nops, 43e00019 08010000 .. as the A16 readout (s15 <- A16),
kit 463's dump:
  <q>_<f>_<p>: q 040e, 1a7e.
Read 292 bytes.  Wipe first.

    python3 -I mk532.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk527  # noqa: E402
import mk530  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%s_%s_%d" % (q, f, p), w, f == "B", p) for q, w in mk530.WORDS[:2] for f in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, b, p) in enumerate(rows, 1):
            pre = K.asm("lda A16, #0x55") + [K.NOP] * 2
            K.write(out, name, mk463.kit(pre + w + [K.NOP] * 2 + mk527.W43E0001908010000, b, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out532"))
