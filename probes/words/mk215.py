"""Two-hundred-and-fifteenth round: the rest of the 14012808 fall-through, 00000019 00040000 .. to 42ed60e7.

After 026003f7 4283ca00 .. (1421) the route runs 00000019 00040000 .. (x19, 4), 1142a817 b20ce19c .. (x17, 3), 840c3592 a0128510 (2), 40c00748 (1),
000001c0 ccf00318 .. (x00, 7: ctl 1, f15 -0xCC4 -> 0xAB9, slots 02c02012 a0000003 and 42ed60e7), then 0xAB9 -> 0xB08 ->
406cc0a7.  Each file is kit 214's frame (seeds, R1 .. R15 0, p prog: p0..p4, p6, p8, p10,
p12..p14; the word; fifteen Rk += 1 markers; a jump to kit 177's readout, R1 .. R15 slots
13 .. 27), one word each.  m177d is 000001c0 ccf00318 .. with f15 = 3 (w1 0x000C0000, w2 bit 0 clear) so its
jump lands in the markers.  Read 276 bytes.
  w1773   00000019 00040000 ae010ee3 15201980
  w1777   1142a817 b20ce19c 40002c00
  w177a   840c3592 a0128510
  w177c   40c00748
  m177d   000001c0 000c0000 00008242 20000001 02000060 00200008 00000000
  w1784   02c02012 a0000003
  w1786   42ed60e7

    python3 -I mk215.py [OUTDIR]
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

WORDS = (
    ("w0000001900040000", [0x00000019, 0x00040000, 0xAE010EE3, 0x15201980]),
    ("w1142a817b20ce19c", [0x1142A817, 0xB20CE19C, 0x40002C00]),
    ("w840c3592a0128510", [0x840C3592, 0xA0128510]),
    ("w40c00748", [0x40C00748]),
    ("m177d", [0x000001C0, 0x000C0000, 0x00008242, 0x20000001, 0x02000060, 0x00200008, 0x00000000]),
    ("w02c02012a0000003", [0x02C02012, 0xA0000003]),
    ("w42ed60e7", [0x42ED60E7]),
)


def frame(word):
    pre = ["rimm R%d, #0" % k for k in range(1, 16)] + [*mk180.p_lines(0, PROG_P)]
    w = K.seeds() + K.asm(*pre) + [K.NOP, K.NOP] + word + [inc(k) for k in range(1, 16)]
    w += jmp17(OUT - len(w))
    assert len(w) <= OUT
    return w + [K.NOP] * (OUT - len(w)) + readout()


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, word) in enumerate(WORDS, 1):
            K.write(out, name, frame(word))
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out215"))
