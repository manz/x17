"""Three-hundred-and-ninetieth round: 00000162 00000000 ..'s p2 against the word it loads.

Kits 361 / 389 saw 00000162 00000000 00044000 38000000 08000810 300410ac clear p2
with stale or patterned Y words; the route had p2 = 1 after it.  Here Y:[e7] holds V before
the seeds (gen.py seeds, e7 = 0x1070), p all P.  census.py's _a frame.
  0ca6_V_P     Y:[0x1070] <- V (0, 1, 2, 0x7FFF, 0x8000, 0xFFFF, 0x6070), p all P (0 / 1).
Read 292 bytes.  Wipe first.

    python3 -I mk390.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

WORD = [0x00000162, 0x00000000, 0x00044000, 0x38000000, 0x08000810, 0x300410AC]
VALUES = (0, 1, 2, 0x7FFF, 0x8000, 0xFFFF, 0x6070)


def kit(v, p):
    pre = K.asm("ldi s2, #%d" % v) + [K.NOP] + K.store(2, 0x1070) + [K.NOP]
    w = pre + C.seeds(False) + K.asm(*K.p_all(p)) + [K.NOP] + WORD + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for v in VALUES:
            for p in (0, 1):
                i += 1
                name = "0ca6_%x_%d" % (v, p)
                K.write(out, name, kit(v, p))
                f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out390"))
