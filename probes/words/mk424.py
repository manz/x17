"""Four-hundred-and-twenty-fourth round: what in the route frame makes 08856819 00004502 .. set p7.

Kits 421-423: from kit 421's route frame 08856819 00004502 .. sets p7 whatever its Y:[old e4] load (s7); from
gen.py seeds (p all 0) it leaves p7 = 0, also whatever s7.  Here the route frame with one group
put back to seed A's values (s, e, R, A) or to p all 0 / all 1, 08856819 00004502 .. alone, census.py's _a frame:
  route      kit 421's frame (control: p7 = 1)
  sA eA RA AA   that group from seeds A
  p0 p1      p1..p15 all 0 / all 1 (p7 included)
Read 292 bytes.  Wipe first.

    python3 -I mk424.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
import mk421 as M  # noqa: E402
import mk422  # noqa: E402

SEED = {"s": [0x100 * k + 0x23 for k in range(1, 16)], "e": [0x1000 + 0x10 * k for k in range(1, 16)],
        "R": [0x3000 + k for k in range(1, 16)], "A": [0x200 + 0x10 * k for k in range(1, 16)]}


def frame(group=None, p=None):
    vals = {"s": M.S, "e": M.E, "R": M.R, "A": M.A}
    if group:
        vals[group] = SEED[group]
    w = []
    for addr in (0x13BA, 0x10A2, 0x10AD):
        w += K.asm("ldi s2, #%#x" % (1 if addr == 0x13BA else 0)) + [K.NOP] + K.store(2, addr) + [K.NOP]
    w += K.asm("lda A1, #0", "ldi s2, #0") + [K.NOP] + K.asm("stx A1, s2") + [K.NOP]
    if p is None:
        w += K.asm(*K.p_all(1, skip=M.P0), *["x18.pclr p%d" % k for k in M.P0])
    else:
        w += K.asm(*K.p_all(p))
    lines = []
    for k in range(1, 16):
        if k != 13:
            lines += K.load24(k, vals["s"][k - 1])
        lines += ["lde e%d, #%#x" % (k, vals["e"][k - 1]), "rimm R%d, #%#x" % (k, vals["R"][k - 1]),
                  "lda A%d, #%#x" % (k, vals["A"][k - 1])]
    return w + K.asm(*lines, *K.load24(13, vals["s"][12])) + [K.NOP]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("route", frame())] + [("%sA" % g, frame(g)) for g in "seRA"]
    rows += [("p%d" % v, frame(p=v)) for v in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words + mk422.tail())
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out424"))
