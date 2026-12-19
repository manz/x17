"""Hundred-and-twenty-fifth round: kit 124 with the decoder's p state.

Kit 124 (decoder e / R / A / s) still left s6 = 0.  On silicon at that jump p4 p6 p8 p9 p10 p12 p13
p14 = 1, the rest 0.  Same sequence and Y cells; slot 0 = s6.  Read 4 bytes.
  p_all8   those eight set
  p_lo     p4 p6 p8 p9 only
  p_hi     p10 p12 p13 p14 only

    python3 -I mk125.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk124", os.path.join(HERE, "mk124.py"))
M124 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M124)

CASES = (("p_all8", (4, 6, 8, 9, 10, 12, 13, 14)), ("p_lo", (4, 6, 8, 9)), ("p_hi", (10, 12, 13, 14)))


def kit(ps):
    w = M124.kit(False, False)
    # insert the p presets just before the two nops that precede the jump word
    q = len(w) - len(K.out_s(6, 0)) - (0x28 + 1 + 2) - 2
    assert w[q] == K.NOP and w[q + 1] == K.NOP and w[q + 2] == M124.WORD[0], (q, hex(w[q + 2]))
    return w[:q] + K.asm(*["x18.pset p%d" % k for k in ps]) + w[q:]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, ps) in enumerate(CASES, 1):
            K.write(out, name, kit(ps))
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out125"))
