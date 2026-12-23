"""Two-hundred-and-forty-first round: which word fills the band with 0x1F.

Kit 240: one band pass (84a00013 23ac6102 .. 42ed60e7, band 0, width 4) writes 0x1F to Y:0x2A70 .. 0x2A73 and
nothing past.  (Its s11 0x1234 was the frame's own planting value: 0xB23 doesn't write s11.)
Kit 240's frame, cut after one word each, reading Y:0x2A71 and Y:0x2A73 back (two files a cut).
Read 276 bytes.
  c176e_71 c176e_73   84a00013 23ac6102 .. 40054e0f a25e0961
  c1770_71 c1770_73   84a00013 23ac6102 .. 026003f7 4283ca00 ..
  c1777_71 c1777_73   84a00013 23ac6102 .. 1142a817 b20ce19c ..
  c177a_71 c177a_73   84a00013 23ac6102 .. 840c3592 a0128510

    python3 -I mk241.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk240  # noqa: E402
from mk212 import W026003F74283CA00  # noqa: E402
from mk215 import WORDS  # noqa: E402
from mk220 import SEQ  # noqa: E402

W = dict(WORDS)


def main(out):
    os.makedirs(out, exist_ok=True)
    cuts = (
        ("c176e", SEQ),
        ("c1770", SEQ + W026003F74283CA00),
        ("c1777", SEQ + W026003F74283CA00 + W["w0000001900040000"] + W["w1142a817b20ce19c"]),
        ("c177a", SEQ + W026003F74283CA00 + W["w0000001900040000"] + W["w1142a817b20ce19c"] + W["w840c3592a0128510"]),
    )
    files = []
    for name, words in cuts:
        mk240.SEQ_ALL = words
        for a in (0x2A71, 0x2A73):
            files.append(("%s_%x" % (name, a & 0xFF), mk240.frame(a)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(files, 1):
            K.write(out, name, w)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out241"))
