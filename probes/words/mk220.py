"""Two-hundred-and-twentieth round: where the 406cc0a7 loop's band bookkeeping happens.

Silicon's fingerprints (f2200c8b passes 1 / 2, 404003aa passes 2 / 3, 00000003 00340108 ..): per pass e7 <- the band
width (4, 4, .., 0x60 last), e3 += it (0x480 -> 0x880 after 49), e12 <- its last line (3, 7, ..,
0x3FF) and e10 <- 0x2A70 + e12.  Y:0x2869 + k holds width - 1 (3, .., 0x1F, 0x5F), and x17 runs
e7 <- Y[0x2869 + e5] at a0142e10 40140274 / 18176ef0 41860000, e3 and e12 untouched.  The 69 slots don't hold e12:
each file copies it into e11 (rop e11 <- e12, 40201787) after the words.  Frame: seeds, R1 ..
R15 0, Y:0x2869 / 0x286A <- 3, the state below, p prog (p0..p4, p6, p8, p10, p12..p14); the
words; e11 <- e12; fifteen Rk += 1 markers; a jump to kit 177's readout.  Read 276 bytes.
  seq_pass1   84a00013 23ac6102 .. 40054e0f a25e0961, e3 0x480, e5 0, e7 0, e12 0 (silicon's pass 1)
  seq_pass2   the same, e3 0x484, e5 1, e7 4, e12 3 (pass 2)
  w1765       84a00013 23ac6102 84a00013 23ac6102, pass-1 state
  w1767       a0142e10 40140274 a0142e10 40140274, pass-1 state
  w1769       18176ef0 41860000 18176ef0 41860000, pass-1 state, e7 0x2869
  w176b       00200014 b2e40f02 00200014 b2e40f02, pass-1 state, e7 3

    python3 -I mk220.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk180  # noqa: E402
from mk175 import jmp17  # noqa: E402
from mk177 import readout  # noqa: E402
from mk212 import PROG_P  # noqa: E402
from mk214 import OUT, inc  # noqa: E402

W84A0001323AC6102 = [0x84A00013, 0x23AC6102]
WA0142E1040140274 = [0xA0142E10, 0x40140274]
W18176EF041860000 = [0x18176EF0, 0x41860000]
W00200014B2E40F02 = [0x00200014, 0xB2E40F02]
W402014E7 = [0x402014E7]
W40054E0FA25E0961 = [0x40054E0F, 0xA25E0961]
SEQ = W84A0001323AC6102 + WA0142E1040140274 + W18176EF041860000 + W00200014B2E40F02 + W402014E7 + W40054E0FA25E0961
E11_E12 = 0x40201787
Y_TABLE = 0x2869


def frame(words, e3, e5, e7, e12):
    w = K.seeds() + K.asm("ldi s11, #3") + [K.NOP]
    w += K.store(11, Y_TABLE) + [K.NOP] + K.store(11, Y_TABLE + 1) + [K.NOP]
    pre = ["rimm R%d, #0" % k for k in range(1, 16)]
    pre += ["lde e3, #%d" % e3, "lde e5, #%d" % e5, "lde e7, #%d" % e7, "lde e12, #%d" % e12]
    pre += [*mk180.p_lines(0, PROG_P)]
    w += K.asm(*pre) + [K.NOP, K.NOP] + words + [E11_E12] + [inc(k) for k in range(1, 16)]
    w += jmp17(OUT - len(w))
    assert len(w) <= OUT
    return w + [K.NOP] * (OUT - len(w)) + readout()


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("seq_pass1", frame(SEQ, 0x480, 0, 0, 0)),
        ("seq_pass2", frame(SEQ, 0x484, 1, 4, 3)),
        ("w84a0001323ac6102", frame(W84A0001323AC6102, 0x480, 0, 0, 0)),
        ("wa0142e1040140274", frame(WA0142E1040140274, 0x480, 0, 0, 0)),
        ("w18176ef041860000", frame(W18176EF041860000, 0x480, 0, Y_TABLE, 0)),
        ("w00200014b2e40f02", frame(W00200014B2E40F02, 0x480, 0, 3, 0)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out220"))
