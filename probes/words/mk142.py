"""Hundred-and-forty-second round: 1365's p1, kit 139 against kit 141.

aba00017 0310a812 26000104's p<S1[7:4]> = p1: kit 141 fits cond 13 on R2 (R2 >= 0 gives 1, 0xFFFF
gives 0), but kit 139 got 0 with R2 = 0.  Kit 139's frame differed from kit 140's: p14 clear, and
A1..A15 left at the seeds.  Here kit 140's y5 frame with 00200017 50010003 .. nopped (kit 141's nop_first) and one
change each; slot 0 = p1.  Read 4 bytes.
  r0        R2 = 0
  r0_p14    R2 = 0, p14 clear
  r0_aseed  R2 = 0, A1..A15 not set (seeds)
  r8000     R2 = 0x8000
  r7fff     R2 = 0x7FFF

    python3 -I mk142.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk140", os.path.join(HERE, "mk140.py"))
M140 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M140)


def kit(r2, p14=True, aset=True):
    saved = (M140.W0020001750010003, dict(M140.R), M140.P, dict(M140.A))
    try:
        M140.W0020001750010003 = [K.NOP] * 3
        M140.R[2] = r2
        if not p14:
            M140.P = tuple(k for k in M140.P if k != 14)
        if not aset:
            M140.A = None
        w = M140.kit(5, True) if aset else _kit_noa(r2)
    finally:
        M140.W0020001750010003, M140.R, M140.P, M140.A = saved[0], saved[1], saved[2], saved[3]
    return w[:len(w) - len(K.out_s(1, 1)) - len(K.out_s(2, 2))]


def _kit_noa(r2):
    w = K.seeds() + K.asm("ldi s9, #5") + K.store(9, 0x129E) + [K.NOP]
    lines = ["lde e%d, #%#x" % (k, M140.E.get(k, 0)) for k in range(1, 16)] + ["rimm R%d, #%#x" % (k, M140.R.get(k, 0)) for k in range(1, 16)]
    lines += K.p_all(0) + ["x18.pset p%d" % k for k in M140.P]
    lines += ["ldi s%d, #%#x" % (k, M140.S.get(k, 0)) for k in range(1, 16) if k != 13] + ["ldi s13, #8"]
    w += K.asm(*lines) + [K.NOP, K.NOP] + [K.NOP] * 3 + M140.WABA000170310A812 + [K.NOP, K.NOP, K.NOP]
    return w + M140.copy_p(1) + K.out_s(12, 0) + K.out_s(1, 1) + K.out_s(2, 2)


CASES = (("r0", dict(r2=0)), ("r0_p14", dict(r2=0, p14=False)), ("r0_aseed", dict(r2=0, aset=False)),
         ("r8000", dict(r2=0x8000)), ("r7fff", dict(r2=0x7FFF)))


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, kw) in enumerate(CASES, 1):
            K.write(out, name, kit(**kw))
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out142"))
