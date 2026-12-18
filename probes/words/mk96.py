"""Ninety-sixth round: kit 95 again, reading the e registers before any store.

kitlib's store() loads e1 with the slot address, so kit 95 read its own readout address.  Here
the readout first copies e1..e4 into s4..s7 (the out_e copy word with other s destinations), then
stores.  80a5d7f7 00fc0003 84013108 at kit q J (jumps J + 0xE on p3), two nop delay bundles, then
s11 <- 0xF (runs only on fall-through), nops to J + 0xE, the readout: slots 0..4 = s11, e1, e2,
e3, e4.  Seeds, p all 0 (p3 as named), e1 = 0x111, e2 = 0x222, e3 = 0x333, s11 = 0.  20 bytes.
  p3_0, p3_1

    python3 -I mk96.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W = [0x80A5D7F7, 0x00FC0003, 0x84013108]


def copy_e(k, d):
    """s<d> <- e<k>: kitlib's out_e copy word with its s9 destination moved to s<d>."""
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def kit(p3):
    w = K.seeds() + K.asm(*K.p_all(0)) + (K.asm("x18.pset p3") if p3 else [])
    w += K.asm("lde e1, #0x111", "lde e2, #0x222", "lde e3, #0x333", "ldi s11, #0") + [K.NOP, K.NOP]
    j = len(w)
    w += W + [K.NOP, K.NOP] + K.asm("ldi s11, #0xf")
    assert len(w) <= j + 0xE, hex(len(w) - j)
    w += [K.NOP] * (j + 0xE - len(w))
    for k in range(1, 5):
        w += copy_e(k, 3 + k)
    w += [K.NOP] + K.out_s(11, 0)
    for k in range(1, 5):
        w += K.out_s(3 + k, k)
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, p3 in enumerate((0, 1), 1):
            K.write(out, "p3_%d" % p3, kit(p3))
            f.write("%d p3_%d one 20\n" % (i, p3))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out96"))
