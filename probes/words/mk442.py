"""Four-hundred-and-forty-second round: what 5d1d016d's ptst p7 reads.

Kit 441: from the route's registers 5d1d016d (ptst 5d1d016d: row 010, h[18:15] = 10, p7) gives
p7 = 0; kit 433 and 981's 7975016d gave 1 from seeds whatever s0 / s12.  The route frame has s3,
s5, s6 and s9 .. s15 = 0, the seeds none.  Guess: rel 10 is != against an s the head names (its
h[10:5] = 0xB, s11?).  5d1d016d alone, census.py's _a frame, gen.py seeds A, p all 0:
  ctl        seeds
  z_K        s_K <- 0 (K = 3, 5, 6, 9 .. 15)
Read 292 bytes.  Wipe first.

    python3 -I mk442.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

PTST = [0x5D1D016D]


def kit(zero):
    body, _ = C.dump_a()
    w = C.seeds(False) + K.asm(*K.p_all(0))
    if zero:
        w += K.asm("ldi s%d, #0" % zero)
    return w + [K.NOP] + PTST + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("ctl", kit(0))] + [("z_%d" % k, kit(k)) for k in (3, 5, 6, 9, 10, 11, 12, 13, 14, 15)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out442"))
