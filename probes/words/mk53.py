"""Fifty-third round: a plog's truth table.

082a09cb (plog p1, p1, p2, #4, #0xE): in an AAC decoder x17 set p1 0 -> 1 here with p2 = 0, where
silicon kept p1 = 0.  Each file sets p1 and p2 as named (other p clear), runs the word, then the
sweep dump (312 bytes): p1.
  pl_00, pl_01, pl_10, pl_11     (p1, p2)

    python3 -I mk53.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk11", os.path.join(HERE, "mk11.py"))
M11 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M11)
SW, FL = M11.SW, M11.FL

PLOG = [0x082A09CB]


def file(p1, p2, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(0))
    ps = {k for k, v in ((1, p1), (2, p2)) if v}
    w += K.asm(*["x18.pset p%d" % k if k in ps else "x18.pclr p%d" % k for k in range(1, 16)]) + [K.NOP, K.NOP]
    return w + PLOG + [K.NOP, K.NOP] + list(FL.dump())


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for p1 in (0, 1):
            for p2 in (0, 1):
                i += 1
                K.write(out, "pl_%d%d" % (p1, p2), file(p1, p2, i))
                f.write("%d pl_%d%d one 312\n" % (i, p1, p2))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out53"))
