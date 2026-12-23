"""Three-hundred-and-fifty-ninth round: 00000018 46a40004 17000a0c a4001004 A8.

alone (p clear): e2 <- R2 - 10 fits both seed sets, but A8 (A 80000003 8000e801 .., B 0xB35) has many
three-term fits on gen.py's linear seeds.  Three random seed sets break the ties: census dump_a
frame (73 slots), p all 0, seeds s / e / A / R k drawn from a fixed RNG in 0x100 .. 0x7FF.
  z_N       seed set N (0, 1, 2); SEEDS in this file lists the values.
Read 292 bytes.  Wipe first.

    python3 -I mk359.py [OUTDIR]
"""
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

WORD = [0x00000018, 0x46A40004, 0x17000A0C, 0xA4001004]
OPS = (("s", "ldi s%d"), ("e", "lde e%d"), ("A", "lda A%d"), ("R", "rimm R%d"))


def seed_set(n):
    rng = random.Random(359 * 16 + n)
    return {"%s%d" % (c, k): rng.randrange(0x100, 0x800) for c, _ in OPS for k in range(1, 16)}


SEEDS = [seed_set(n) for n in range(3)]


def kit(n):
    lines = ["%s, #%#x" % (op % k, SEEDS[n]["%s%d" % (c, k)]) for k in range(1, 16) for c, op in OPS]
    w = K.asm(*lines) + K.asm(*K.p_all(0)) + [K.NOP] + WORD + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for n in range(3):
            K.write(out, "z_%d" % n, kit(n))
            f.write("%d z_%d one 292\n" % (n + 1, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out359"))
