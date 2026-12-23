"""Four-hundred-and-sixty-second round: b4000017 b802a016 ..'s s8 and p1.

Kit 461: b4000017 b802a016 .. (x17 b4000017 b802a016 c0026081) writes e2 <- e2 - 1, A13 <- A13 + 1, p1 <- 1 and
s8 <- a 24-bit value (A 0x00A939, B 0xFED78A) fitting no seed: perhaps X:[A13] (stale X) read
before the step, and p1 perhaps e2's count (e2 - 1 > 0 in both).  Kit 461's A frame (Y plants,
p all 0), with X planted first at 0x2CF / 0x2D0 / 0x2D1 = 0x0ABCDE / 0x123456 / 0x0FEDCB:
  plant       as is (A13 = 0x2D0)
  e2_1        e2 = 1 after the seeds
  e2_2        e2 = 2
  e2_8000     e2 = 0x8000
Read 292 bytes.  Wipe first.

    python3 -I mk462.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import census as C  # noqa: E402
import mk459  # noqa: E402
import mk461  # noqa: E402

XPLANTS = [(0x2CF, 0x0ABCDE), (0x2D0, 0x123456), (0x2D1, 0x0FEDCB)]
C8C = mk461.WORDS[1][1]


def kit(e2=None):
    w = mk459.plant(XPLANTS) + mk461.plant(False) + C.seeds(False)
    if e2 is not None:
        w += K.asm("lde e2, #%#x" % e2)
    w += K.asm(*K.p_all(0)) + [K.NOP] + C8C + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("plant", kit()), ("e2_1", kit(1)), ("e2_2", kit(2)), ("e2_8000", kit(0x8000))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out462"))
