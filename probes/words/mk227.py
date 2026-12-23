"""Two-hundred-and-twenty-seventh round: an R behind the band step.

Silicon per pass: e3 += width, e12 = e3 - 0x481.  No word on the pass moved e3 in a kit, and
18176ef0 41860000 wrote e12 <- -1 whatever e3 and Y: every one of those kits had R1 .. R15 0, so an
"e3 += Rk" or "e12 <- Rk - 1" reads as nothing / -1 there.  Here every R is seeded Rk = 0x10 k
(no zeroing), the band state (e3 0x480, e7 4, e12 0x123, e10 0), p prog; the word; e11 <- e12
(40201787); four markers (R1 .. R4 += 1); a jump to kit 177's readout.  Read 276 bytes.
  r_1765 r_1767 r_1769 r_176b r_176d r_176e r_1770 r_1773 r_1777 r_177a r_177c r_1784 r_1786
  r_aba r_aa3 r_aa4

    python3 -I mk227.py [OUTDIR]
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
from mk212 import PROG_P, W026003F74283CA00  # noqa: E402
from mk214 import OUT, inc  # noqa: E402
from mk215 import WORDS  # noqa: E402
from mk220 import E11_E12, W84A0001323AC6102, WA0142E1040140274, W18176EF041860000, W00200014B2E40F02, W402014E7, W40054E0FA25E0961  # noqa: E402
from mk224 import BAND  # noqa: E402


def frame(word):
    pre = ["rimm R%d, #%d" % (k, 0x10 * k) for k in range(1, 16)] + list(BAND)
    pre += [*mk180.p_lines(0, PROG_P)]
    w = K.seeds() + K.asm(*pre) + [K.NOP, K.NOP] + word + [E11_E12] + [inc(k) for k in range(1, 5)]
    w += jmp17(OUT - len(w))
    assert len(w) <= OUT
    return w + [K.NOP] * (OUT - len(w)) + readout()


def main(out):
    os.makedirs(out, exist_ok=True)
    w = dict(WORDS)
    named = (
        ("r_84a0001323ac6102", W84A0001323AC6102), ("r_a0142e1040140274", WA0142E1040140274), ("r_18176ef041860000", W18176EF041860000), ("r_00200014b2e40f02", W00200014B2E40F02),
        ("r_402014e7", W402014E7), ("r_40054e0fa25e0961", W40054E0FA25E0961), ("r_026003f74283ca00", W026003F74283CA00), ("r_0000001900040000", w["w0000001900040000"]),
        ("r_1142a817b20ce19c", w["w1142a817b20ce19c"]), ("r_840c3592a0128510", w["w840c3592a0128510"]), ("r_40c00748", w["w40c00748"]),
        ("r_02c02012a0000003", w["w02c02012a0000003"]), ("r_42ed60e7", w["w42ed60e7"]), ("r_aba", [0x40240AA7]),
        ("r_406cc0a7", [0x406CC0A7]), ("r_a2000010be07636d", [0xA2000010, 0xBE07636D]),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, word) in enumerate(named, 1):
            K.write(out, name, frame(word))
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out227"))
