"""Three-hundred-and-thirty-fifth round: 80000019 28cc020e ..'s p1, a run of words.

Silicon, packet 0: p1 0 at 0bcd20b2 23b80068 (jp readouts), 1 at 80000019 28cc020e .. (it jumps + 0xA33, 1484).  The
words between, alone:
  w_Q_P     word Q, gen.py seeds, p1 .. p15 all P (0 or 1).
  z_Q_P     the same on zero seeds.
  f_Q_K     gen.py seeds, p all 0 but pK (K 2 .. 15, one at a time), for p-to-p1 moves.
Out p1, R7, e7, R13 (slots 0 .. 3).  Read 16 bytes.

    python3 -I mk335.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk330 import zero_seeds  # noqa: E402

WORDS = {
    0x0BCD20B223B80068: [0x0BCD20B2, 0x23B80068],
    0x0BC000D22AF80388: [0x0BC000D2, 0x2AF80388],
    0x9C04E9552200298B: [0x9C04E955, 0x2200298B],
    0x402DAEE7: [0x402DAEE7],
}


def kit(q, ps, zero):
    w = (zero_seeds() if zero else K.seeds()) + K.asm(*K.p_all(0))
    if ps:
        w += K.asm(*("x18.pset p%d" % k for k in ps))
    w += [K.NOP] + WORDS[q] + [K.NOP] * 3
    return w + K.out_p(1, 0) + K.out_r(7, 1) + K.out_e(7, 2) + K.out_r(13, 3) + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    files = []
    for q in WORDS:
        for p in (0, 1):
            ps = tuple(range(1, 16)) if p else ()
            files += [("w_%x_%d" % (q, p), kit(q, ps, False)), ("z_%x_%d" % (q, p), kit(q, ps, True))]
        files += [("f_%x_%d" % (q, k), kit(q, (k,), False)) for k in range(2, 16)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 16\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out335"))
