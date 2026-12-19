"""Hundred-and-fifty-fourth round: 1379's loop with its real delay slot.

Kit 153: c0400668 loops back to the e6 count while it left e6 > 0, one delay slot per taken branch.
In the longer program that slot is a014a610 4014026f (ystm, fn 10 read: e<h[12:9]> = e3 <- R5 +
0x26FA, x17's reading), yet silicon stored contiguously through e3 and made one pass more than
x17's model (e6 ending 0xFFFF).  Here kit 151's loop (Y:[0x300..] = 0x100 + k, e2 0x300, e3 0x400,
R5 = 0x1F, e6 = 3) with that bundle after c0400668, then nops; slots 0..4 = e2, e3, e6, s1, R5.
Read 20 bytes; host-peek Y:[0x400..0x407] and Y:[0x2719..0x271C] too.
  slot_real   a014a610 4014026f after c0400668
  slot_nop    nop + nop after it (the control)

    python3 -I mk154.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk151", os.path.join(HERE, "mk151.py"))
M151 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M151)


def kit(slot):
    w = K.seeds() + K.asm(*K.p_all(0))
    for k in range(16):
        w += K.asm("ldi s9, #%#x" % (0x100 + k)) + K.store(9, 0x300 + k) + [K.NOP]
    w += K.asm("lde e2, #0x300", "lde e3, #0x400", "lde e6, #3", "ldi s1, #0", "rimm R5, #0x1f") + [K.NOP, K.NOP]
    w += M151.BODY + slot + [K.NOP] * 6
    c = M151.copy_e
    w += c(2, 12) + K.out_s(12, 0) + c(3, 12) + K.out_s(12, 1) + c(6, 12) + K.out_s(12, 2) + K.out_s(1, 3)
    return w + K.out_r(5, 4)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, slot) in enumerate((("slot_real", [0xA014A610, 0x4014026F]), ("slot_nop", [K.NOP, K.NOP])), 1):
            K.write(out, name, kit(slot))
            f.write("%d %s one 20\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out154"))
