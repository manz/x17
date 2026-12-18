"""Ninety-fifth round: does fact 927's jump form also load an e from its head?

80a5d7f7 00fc0003 84013108 (x17, S1[23:18] = 0x3F: jumps q + 0xE on p<S2[15:12]> = p3).  Its
#h[20:5] is 0x2EBF and S1[16:15] = 1.  Each file: seeds, p all 0 (p3 as named), e1 = 0x111,
e2 = 0x222, e3 = 0x333; the word at q J; two nop delay bundles; fall-through readout (s11 <- 0xF);
nops to J + 0xE; target readout (s11 <- 0xB).  Slots 0..4 = s11 (path), e1, e2, e3, e4 (20 bytes).
  p3_0, p3_1

    python3 -I mk95.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W = [0x80A5D7F7, 0x00FC0003, 0x84013108]


def readout(tag):
    return K.asm("ldi s11, #%d" % tag) + [K.NOP] + K.out_s(11, 0) + K.out_e(1, 1) + K.out_e(2, 2) + K.out_e(3, 3) + K.out_e(4, 4) + K.asm("x17.halt")


def kit(p3):
    w = K.seeds() + K.asm(*K.p_all(0)) + (K.asm("x18.pset p3") if p3 else [])
    w += K.asm("lde e1, #0x111", "lde e2, #0x222", "lde e3, #0x333", "ldi s11, #0") + [K.NOP, K.NOP]
    j = len(w)
    w += W + [K.NOP, K.NOP]
    fall = readout(0xF)
    # The fall-through readout must not reach J + 0xE: put it after the target, behind a br.
    w += [0x00000008 | 0x40 << 11, K.NOP, K.NOP]
    assert len(w) <= j + 0xE, hex(len(w) - j)
    w += [K.NOP] * (j + 0xE - len(w)) + readout(0xB)
    q = j + 3 + 2
    w += [K.NOP] * (q + 0x40 - len(w)) + fall
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, p3 in enumerate((0, 1), 1):
            K.write(out, "p3_%d" % p3, kit(p3))
            f.write("%d p3_%d one 20\n" % (i, p3))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out95"))
