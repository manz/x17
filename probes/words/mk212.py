"""Two-hundred-and-twelfth round: the 14012808 fall-through, where x17 now stops (026003f7 4283ca00 ..).

With 1420, x17 runs the 406cc0a7 loop the silicon way: the br at 14012808 falls through into
84a00013 23ac6102 .., and x17 has no decode for 026003f7 4283ca00 ..'s 026003f7 4283ca00 8c0a0ac0.  Silicon's pass-2
fingerprint (fp21) had e7 4, e10 0x2A73 and e12 3, where x17 reads 0x176D as e10 <- e7 (3) and
40054e0f a25e0961 as e12 <- 0x2A70: kit those two as well.  prog is x17's p at 026003f7 4283ca00 ..: p0..p4, p6, p8, p10,
p12..p14.
  w1770_lad       026003f7 4283ca00 ..: the ladder, p prog.  20 bytes.
  w1770_lad_none  026003f7 4283ca00 ..: the ladder, p all 0.  20 bytes.
  w1770_prog      026003f7 4283ca00 ..: the 69-slot readout, p prog.  276 bytes.
  w1770_p0        026003f7 4283ca00 ..: the 69-slot readout, p all 0.  276 bytes.
  w176d_e7        402014e7: the 69-slot readout, p prog, e7 3.  276 bytes.
  w176e_prog      40054e0f a25e0961 40054e0f a25e0961: the 69-slot readout, p prog.  276 bytes.

    python3 -I mk212.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk180  # noqa: E402
from mk184 import full  # noqa: E402

W026003F74283CA00 = [0x026003F7, 0x4283CA00, 0x8C0A0AC0]
W402014E7 = [0x402014E7]
W40054E0FA25E0961 = [0x40054E0F, 0xA25E0961]
PROG_P = (1, 2, 3, 4, 6, 8, 10, 12, 13, 14)


def main(out):
    os.makedirs(out, exist_ok=True)
    mk180.WORD = W026003F74283CA00  # mk180.lad reads its module's WORD
    files = (
        ("w026003f74283ca00_lad", mk180.lad(0, PROG_P), 20),
        ("w026003f74283ca00_lad_none", mk180.lad(0, ()), 20),
        ("w026003f74283ca00_prog", full(W026003F74283CA00, 0, PROG_P), 276),
        ("w026003f74283ca00_p0", full(W026003F74283CA00, 0, ()), 276),
        ("w402014e7_e7", full(W402014E7, 0, PROG_P, ("lde e7, #3",)), 276),
        ("w40054e0fa25e0961_prog", full(W40054E0FA25E0961, 0, PROG_P), 276),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, n) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one %d\n" % (i, name, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out212"))
