"""Four-hundred-and-twenty-third round: 08856819 00004502 ..'s s7 from Y:[e4]?

Kit 422: X cells and s2 .. s5 leave 08856819 00004502 ..'s s7 alone; kit 421's route frame (Y:[0x10A2] =
Y:[0x10AD] = 0) gives s7 = 0 and p7 = 1, seeds give s7 = 0x421C / 0x487 and p7 = 0.  Guess:
s7 <- Y:[e4], e4 stepping 0x10A2 -> 0x10AD on the route.  census.py's _a frame, 08856819 00004502 .. alone:
  r_ab       route frame, Y:[0x10A2] = 0x123, Y:[0x10AD] = 0x456
  r_a        route frame, Y:[0x10A2] = 0x123 only
  r_b        route frame, Y:[0x10AD] = 0x456 only
  a_z        seeds A, p all 0, Y:[0x1040] = Y:[0x104B] = Y:[0x40AE] = 0
  a_v        seeds A, p all 0, Y:[0x1040] = 0x111, Y:[0x104B] = 0x222, Y:[0x40AE] = 0x333
Read 292 bytes.  Wipe first.

    python3 -I mk423.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
import mk421  # noqa: E402
import mk422  # noqa: E402


def yset(cells):
    w = []
    for addr, v in cells:
        w += K.asm("ldi s2, #%#x" % v) + [K.NOP] + K.store(2, addr) + [K.NOP]
    return w


def route(cells):
    # the frame stores Y:[0x10A2] = Y:[0x10AD] = 0 first; these go after it, then e1 / s2 back
    return mk421.frame(1, 0) + yset(cells) + K.asm("lde e1, #0x10a2", "ldi s2, #0x30") + [K.NOP] + mk422.tail()


def seeded(cells):
    return yset(cells) + C.seeds(False) + K.asm(*K.p_all(0)) + [K.NOP] + mk422.tail()


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("r_ab", route([(0x10A2, 0x123), (0x10AD, 0x456)])), ("r_a", route([(0x10A2, 0x123)])),
            ("r_b", route([(0x10AD, 0x456)])),
            ("a_z", seeded([(0x1040, 0), (0x104B, 0), (0x40AE, 0)])),
            ("a_v", seeded([(0x1040, 0x111), (0x104B, 0x222), (0x40AE, 0x333)]))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out423"))
