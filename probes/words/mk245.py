"""Two-hundred-and-forty-fifth round: one store at e10, or a loop?

Kit 244: 026003f7 4283ca00 .. + 0x177C fills Y:0x2A70 (= e10 then); 40c00748 alone was never read at its own e10;
the chain fills 0x2A70 .. 0x2A73 with e10 0x2A73 at the end, and without 00000019 00040000 .. it never ends.
Kit 243's frame and preset (e7 4, e10 4, e12 0, e14 0, R1 0x2A70, R11 0, s3 0x55, p prog).
Read 276 bytes.
  s_at_e10    40c00748 alone, e10 0x2A73, e12 3, R1 0x2A70, s3 0x55; read 0x2A73 (store at e10?
              s3's value?)
  only1770    026003f7 4283ca00 .. alone; read 0x2A70 (does 026003f7 4283ca00 .. store?)
  mark_71     the chain with a marker after each word (R5 += 1 after 026003f7 4283ca00 .., R6 after 00000019 00040000 .., R7
              after 1142a817 b20ce19c .., R8 after 840c3592 a0128510, R9 after 40c00748); read 0x2A71
  mark_72     the same; read 0x2A72

    python3 -I mk245.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk212 import W026003F74283CA00  # noqa: E402
from mk214 import inc  # noqa: E402
from mk215 import WORDS  # noqa: E402
from mk243 import PRESET, run  # noqa: E402

W = dict(WORDS)


def main(out):
    os.makedirs(out, exist_ok=True)
    marked = (W026003F74283CA00 + [inc(5)] + W["w0000001900040000"] + [inc(6)] + W["w1142a817b20ce19c"] + [inc(7)] + W["w840c3592a0128510"]
              + [inc(8)] + W["w40c00748"] + [inc(9)])
    single = ("lde e10, #0x2a73", "lde e12, #3", "rimm R1, #0x2a70", "ldi s3, #0x55")
    files = (
        ("s_at_e10", run(W["w40c00748"], single, 0x2A73)),
        ("only1770", run(W026003F74283CA00, PRESET, 0x2A70)),
        ("mark_71", run(marked, PRESET, 0x2A71)),
        ("mark_72", run(marked, PRESET, 0x2A72)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(files, 1):
            K.write(out, name, w)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out245"))
