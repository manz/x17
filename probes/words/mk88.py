"""Eighty-eighth round: where AAC 0x6BB's jump lands, and how many slots it runs.

10a28819 48ec0513 00000000 e0000001 at kit q J.  Slots: ldi s3, #1; ldi s4, #1; ldi s5, #1 (s3..s5
preset 0); then the fall-through exit (s9 <- 0xF, slot 4 <- s9, halt).  Pads, each ldi s9, #tag and a
br to the common readout: q J + 0x120A (tag 0xA, silicon's landing by its first arrivals) and q
J + 0x123B (tag 0xB, x17's), nop sleds before each.  Readout: slots 0..3 = s3, s4, s5, s9.  16
bytes.  Files: p all 0, p all 1, p as silicon there (p1 0, p2..p15 1).

    python3 -I mk88.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W = [0x10A28819, 0x48EC0513, 0x00000000, 0xE0000001]


def br(off):
    return [0x00000008 | (off & 0x7FF) << 11, K.NOP, K.NOP]


def kit(p_lines):
    w = K.seeds() + K.asm("ldi s3, #0", "ldi s4, #0", "ldi s5, #0", "ldi s9, #0") + K.asm(*p_lines) + [K.NOP, K.NOP]
    j = len(w)
    w += W + K.asm("ldi s3, #1") + K.asm("ldi s4, #1") + K.asm("ldi s5, #1")
    w += K.asm("ldi s9, #0xf") + [K.NOP] + K.out_s(9, 4) + K.asm("x17.halt")
    common = j + 0x1300
    for tag, at in ((0xA, j + 0x120A), (0xB, j + 0x123B)):
        assert len(w) <= at, hex(len(w))
        w += [K.NOP] * (at - len(w))
        q = len(w) + 1
        w += K.asm("ldi s9, #%d" % tag) + br(common - q)
    w += [K.NOP] * (common - len(w))
    return w + K.out_s(3, 0) + K.out_s(4, 1) + K.out_s(5, 2) + K.out_s(9, 3)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("j6bb_p0", K.p_all(0)), ("j6bb_p1", K.p_all(1)), ("j6bb_psi", K.p_all(1) + ["x18.pclr p1"])]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, pl) in enumerate(files, 1):
            K.write(out, name, kit(pl))
            f.write("%d %s one 20\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out88"))
