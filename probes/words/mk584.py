"""Five-hundred-and-eighty-fourth round: where 00000019 08000a40 .. and 00000017 56000180 .. jump, and 3091d817 000001e0 ..'s count.

  l<qqqq>_<p2>: the word with p2 as named, straight into a sled of single words (e2 .. e15 <- 0x7700 +
  k, then s1 .. s12 the same): those that kept their seed were jumped over.
  c<v>: 3091d817 000001e0 .., frame A with e15 = v: its p11.
Read 292 bytes.  Wipe first.

    python3 -I mk584.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
from mk583 import NOP2, W, frame  # noqa: E402

SLED = K.asm(*["lde e%d, #%#x" % (k, 0x7700 + k) for k in range(2, 16)]) + K.asm(*["ldi s%d, #%#x" % (k, 0x7700 + k) for k in range(1, 13)])


def rows():
    out = []
    for q in ("0000001908000a40", "c0a7a01600000513", "0000001756000180"):
        out += [("l%s_%d" % (q, p), mk463.kit((K.asm("x18.pset p2") if p else []) + NOP2 + W[q] + SLED, False, 0)) for p in (0, 1)]
    return out + [("c%x" % v, frame("3091d817000001e0", K.asm("lde e15, #%#x" % v) + NOP2)) for v in (0, 1, 0x8000)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out584"))
