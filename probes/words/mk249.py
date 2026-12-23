"""Two-hundred-and-forty-ninth round: who stores the band's first line.

Kit 248: under 1142a817 b20ce19c ..'s repeat, 840c3592 a0128510 + 0x177C run e14 + 1 times, e12 stepping 1 before each
840c3592 a0128510, storing s3 at R1 + 1 .. R1 + e14 + 1 (0x2A71 .. 0x2A73 for e14 2), never at R1 itself.
Kit 240's program sequence did fill 0x2A70.  Read 276 bytes.
  chain_70    kit 243's chain (preset e10 4); read 0x2A70
  c70_ac_70   026003f7 4283ca00 .., then 1142a817 b20ce19c .. (p5 set), 840c3592 a0128510, 40c00748, markers; kit 243's preset; read 0x2A70
  prog_mark   kit 240's program sequence (pass-1 state, band 0) through 40c00748, then the twelve
              markers; read 0x2A70.  A1's step is the round count, e11 (copied from e12) e12's end

    python3 -I mk249.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk212 import PROG_P, W026003F74283CA00  # noqa: E402
from mk214 import inc  # noqa: E402
from mk215 import WORDS  # noqa: E402
from mk220 import SEQ  # noqa: E402
from mk228 import STATE  # noqa: E402
from mk243 import PRESET, run  # noqa: E402
from mk246 import MARKS  # noqa: E402

W = dict(WORDS)


def main(out):
    os.makedirs(out, exist_ok=True)
    marks = [inc(k) for k in MARKS]
    p5 = tuple(sorted(PROG_P + (5,)))
    chain = W026003F74283CA00 + W["w0000001900040000"] + W["w1142a817b20ce19c"] + W["w840c3592a0128510"] + W["w40c00748"]
    files = [
        ("chain_70", run(chain, PRESET, 0x2A70)),
        ("c70_ac_70", run(W026003F74283CA00 + W["w1142a817b20ce19c"] + W["w840c3592a0128510"] + W["w40c00748"] + marks, PRESET, 0x2A70, p5)),
        ("prog_mark", run(SEQ + chain + marks, STATE, 0x2A70)),
    ]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(files, 1):
            K.write(out, name, w)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out249"))
