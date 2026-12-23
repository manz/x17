"""Five-hundred-and-seventy-ninth round: what does 00000016 54640000 .. put in p1?

Kit 161 (1388) saw 00000016 54640000 4002e740 set p1 whatever e6, R7 and p held.  In packet 3
silicon goes on to caa0004b, so p1 is clear there.  The word alone, kit 463's dump after it:
  f<f><p>: frame f, p all p.       z<g>: frame A, group g zero (all: every group).
  quiet, loud: the registers as x17 has them there in packet 2 and in packet 3.
  q_<reg>: quiet with that one register loud.       l_<reg>: loud with that one register quiet.
Read 292 bytes.  Wipe first.

    python3 -I mk579.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk544  # noqa: E402

W0000001654640000 = [0x00000016, 0x54640000, 0x4002E740]
QUIET = {"s4": 4, "s5": 0x68, "s7": 1, "s8": 1, "s11": 0, "e3": 0x11F, "e4": 1, "e6": 0x13CE, "e10": 0x285A,
         "e11": 0x14D4, "e12": 0x3A0, "e13": 0, "e14": 0xFFFF, "e15": 0, "R2": 0x7F, "R7": 0, "R8": 0, "R9": 0x30,
         "R10": 0x31, "R12": 1, "R13": 0x110, "A3": 0x31, "A4": 1, "A5": 0xE, "A6": 1, "A7": 0x31, "A8": 1, "A9": 1,
         "A10": 0, "A12": 0x480, "A15": 1}
LOUD = {"s4": 5, "s5": 0x7E, "s11": 2, "e13": 3, "e15": 0x10D4, "R8": 0x31, "R9": 3, "R13": 2, "A5": 0x24, "A10": 2}
LOAD = {"s": "ldi %s, #%#x", "e": "lde %s, #%#x", "R": "rimm %s, #%#x", "A": "lda %s, #%#x"}


def state(regs):
    return mk544.zero("seRA") + K.asm(*[LOAD[r[0]] % (r, v) for r, v in regs.items()]) + [K.NOP] * 2


def rows():
    out = [("f%s%d" % (f, p), mk463.kit(W0000001654640000, f == "B", p)) for f in "AB" for p in (0, 1)]
    out += [("z%s" % (g if len(g) == 1 else "all"), mk463.kit(mk544.zero(g) + W0000001654640000, False, 0)) for g in ("s", "e", "R", "A", "seRA")]
    loud = dict(QUIET, **LOUD)
    sets = [("quiet", QUIET), ("loud", loud)]
    sets += [("q_%s" % r, dict(QUIET, **{r: LOUD[r]})) for r in LOUD]
    sets += [("l_%s" % r, dict(loud, **{r: QUIET[r]})) for r in LOUD]
    return out + [(n, mk463.kit(state(regs) + W0000001654640000, False, 0)) for n, regs in sets]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out579"))
