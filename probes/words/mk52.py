"""Fifty-second round: which register a ptst's "even" test reads.

5d5e016d (row 010, cond 10, h[18:15] = 12: 824's "x even" with b = s8 by x17's index rule) left p7
= 0 with s8 = 0 and s8 = 1, while the seeds' s12 (0xC23) and s4 (0x423) were odd.  Here every s
is 1 (odd) except the ones named, p all 0, then the ptst and the sweep dump (312 bytes): p7.
  e_none      all odd
  e_s8        s8 = 2
  e_s12       s12 = 2
  e_s4        s4 = 2
  e_s0        s0 stays 0 (it always does); s8, s12, s4 odd: the same as e_none, a control
  e_all       s4, s8, s12 = 2

    python3 -I mk52.py [OUTDIR]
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

PTST = [0x5D5E016D]


def file(evens, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(0))
    w += K.asm(*["ldi s%d, #%d" % (k, 2 if k in evens else 1) for k in range(1, 16)])
    w += K.asm(*K.p_all(0)) + [K.NOP, K.NOP]
    return w + PTST + [K.NOP, K.NOP] + list(FL.dump())


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("e_none", set()), ("e_s8", {8}), ("e_s12", {12}), ("e_s4", {4}), ("e_s0", set()), ("e_all", {4, 8, 12})]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, ev) in enumerate(files, 1):
            K.write(out, name, file(ev, i))
            f.write("%d %s one 312\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out52"))
