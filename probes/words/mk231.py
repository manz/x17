"""Two-hundred-and-thirty-first round: the pass in program order, and e12's late +2.

Kit 230: 1142a817 b20ce19c .. alone is + 1 whatever the state, and no word or taken jump writes e3; in sequence
e12 goes 0 (to 00000019 00040000 ..) -> 3 (1142a817 b20ce19c ..), and e3 is 0x480 at 42ed60e7 but 0x484 at the next pass.  So
both look like sequence effects.  Kit 228's program state (R 0, Y:0x2869 <- 3, e13 0x11F, e3
0x480, e5 0, e7 0, e12 0, e10 0, p prog), the words, e11 <- e12, readout at 0x180.
  nops_1773    84a00013 23ac6102 .. 00000019 00040000 .., six nops, then the copy (does e12 move on its own?)
  spread_1777  84a00013 23ac6102 .. 1142a817 b20ce19c .. with two nops after every word
  pass         84a00013 23ac6102 .. 42ed60e7, 000001c0 ccf00318 .. landing on 484009eb (taken, slots 40240aa7 / 40000005), 043cd808
               (br p1 taken, slots nops), 406cc0a7, a2000010 be07636d, then the copy: one whole pass, the
               jumps' offsets as in the program (484009eb + 0x4F, 0xB08 - 0x65)
  pass_ab9     the same, the copy at 484009eb's landing instead of 043cd808

    python3 -I mk231.py [OUTDIR]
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
from mk215 import WORDS  # noqa: E402
from mk220 import E11_E12, SEQ, W84A0001323AC6102, WA0142E1040140274, W18176EF041860000, W00200014B2E40F02, W402014E7, W40054E0FA25E0961, Y_TABLE  # noqa: E402
from mk228 import STATE  # noqa: E402
from mk228 import frame as frame228  # noqa: E402

OUT = 0x180
W = dict(WORDS)
NOP = K.NOP


def setup():
    w = K.seeds() + K.asm("ldi s11, #3") + [NOP] + K.store(11, Y_TABLE) + [NOP]
    pre = ["rimm R%d, #0" % k for k in range(1, 16)] + list(STATE) + [*mk180.p_lines(0, PROG_P)]
    return w + K.asm(*pre) + [NOP, NOP]


def x00_jump(off):
    """000001c0 ccf00318 .. with f15 = off (15-bit signed): {w2[0], w1[31:18]}."""
    f = off & 0x7FFF
    return [0x000001C0, (f & 0x3FFF) << 18 | 0x00000318, 0x00008242 | f >> 14,
            0x20000001, 0x02000060, 0x00200008, 0x00000000]


def whole_pass(stop_at_b08):
    w = setup()
    skip = len(w)
    w += [0, 0, 0]
    aa3 = len(w) + 4
    w += [NOP] * 4
    assert len(w) == aa3
    w += [0x406CC0A7, 0xA2000010, 0xBE07636D, NOP, E11_E12]
    w += jmp17(OUT - len(w))
    ab9 = aa3 + 0x16
    w += [NOP] * (ab9 - len(w))
    if stop_at_b08:
        w += [0x484009EB, 0x40240AA7, 0x40000005]
    else:
        w += [E11_E12] + jmp17(OUT - len(w) - 1)
    b08 = ab9 + 0x4F
    w += [NOP] * (b08 - len(w))
    w += [0x043CD808, NOP, NOP]
    start = len(w)
    seq = SEQ + W026003F74283CA00 + W["w0000001900040000"] + W["w1142a817b20ce19c"] + W["w840c3592a0128510"] + W["w40c00748"]
    w += seq
    q177d = len(w)
    w += x00_jump(ab9 - q177d) + W["w02c02012a0000003"] + W["w42ed60e7"] + [NOP] * 3
    w[skip:skip + 3] = jmp17(start - skip)
    assert len(w) <= OUT, hex(len(w))
    return w + [NOP] * (OUT - len(w)) + readout()


def spaced(words_list, gap):
    out = []
    for word in words_list:
        out += word + [NOP] * gap
    return out


def main(out):
    os.makedirs(out, exist_ok=True)
    to_1773 = SEQ + W026003F74283CA00 + W["w0000001900040000"]
    parts = [W84A0001323AC6102, WA0142E1040140274, W18176EF041860000, W00200014B2E40F02, W402014E7, W40054E0FA25E0961, W026003F74283CA00, W["w0000001900040000"], W["w1142a817b20ce19c"]]
    files = (
        ("nops_1773", frame228(to_1773 + [NOP] * 6)),
        ("spread_1777", frame228(spaced(parts, 2))),
        ("pass", whole_pass(True)),
        ("pass_ab9", whole_pass(False)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out231"))
