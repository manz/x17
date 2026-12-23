"""Hundred-and-forty-first round: what 1365's p1 reads from the bundle before it.

Kit 140: 00200017 50010003 a0000044 then aba00017 0310a812 26000104 set p1 = 1 (Y loaded 5 or 0);
the second alone in the same registers left 0 (kit 139), the first alone too.  The first writes
R2 / e2 <- #h[20:5] = 0 and s1 <- Y.  1020's p<S1[7:4]> was read as cond 13 on R<S2[4:1]> = R2
(R2 0x12A6 before the first word here, 0 after it).  Kit 140's y5 frame with one change each;
slot 0 = p1.  Read 4 bytes.
  imm10      first word's # = 0x10 (00200217)
  nop_first  first word replaced by nops (R2 stays 0x12A6)
  nop_neg    first word nops, R2 = 0xFFFF
  neg_first  first word kept, R2 = 0xFFFF before it

    python3 -I mk141.py [OUTDIR]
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


def kit(first, r2):
    saved_w, saved_r = M140.W0020001750010003, dict(M140.R)
    try:
        M140.W0020001750010003 = first
        M140.R[2] = r2
        w = M140.kit(5, True)
    finally:
        M140.W0020001750010003, M140.R = saved_w, saved_r
    return w[:len(w) - len(K.out_s(1, 1)) - len(K.out_s(2, 2))]


CASES = (("imm10", [0x00200217, 0x50010003, 0xA0000044], 0x12A6), ("nop_first", [K.NOP] * 3, 0x12A6),
         ("nop_neg", [K.NOP] * 3, 0xFFFF), ("neg_first", [0x00200017, 0x50010003, 0xA0000044], 0xFFFF))


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, first, r2) in enumerate(CASES, 1):
            K.write(out, name, kit(first, r2))
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out141"))
