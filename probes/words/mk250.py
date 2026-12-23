"""Two-hundred-and-fiftieth round: the store at the band's first line.

Kit 249: the chain (026003f7 4283ca00 .., 00000019 00040000 .., 1142a817 b20ce19c .., 840c3592 a0128510, 40c00748) and the program sequence fill R1 + 0
too, with three rounds storing R1 + 1 .. R1 + 3; kit 248's 1142a817 b20ce19c ..-alone repeat never stored
R1 + 0.  Read 276 bytes.
  c7073_70    026003f7 4283ca00 .., 00000019 00040000 ..; kit 243's preset; read 0x2A70 (does 00000019 00040000 .. store at e10?)
  s1773_73    00000019 00040000 .. alone, e10 0x2A73, s3 0x55, e14 3; read 0x2A73
  ac_pre_6c   1142a817 b20ce19c .. (p5 set), 840c3592 a0128510, 40c00748, markers; kit 248's state with e10 0x2A6C; read
              0x2A6C (does the first round store at e10 as it was?)
  c7077_70    026003f7 4283ca00 .., 1142a817 b20ce19c .. (p5 set), markers, no 840c3592 a0128510 / 40c00748; kit 243's preset; read 0x2A70

    python3 -I mk250.py [OUTDIR]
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
from mk243 import PRESET, run  # noqa: E402
from mk246 import MARKS  # noqa: E402
from mk248 import ST  # noqa: E402

W = dict(WORDS)


def main(out):
    os.makedirs(out, exist_ok=True)
    marks = [inc(k) for k in MARKS]
    p5 = tuple(sorted(PROG_P + (5,)))
    s73 = ("lde e10, #0x2a73", "ldi s3, #0x55", "lde e14, #3", "rimm R1, #0x2a70", "lde e12, #3")
    pre6c = tuple(x for x in ST if not x.startswith("lde e10")) + ("lde e10, #0x2a6c",)
    files = [
        ("c7073_70", run(W026003F74283CA00 + W["w0000001900040000"], PRESET, 0x2A70)),
        ("s0000001900040000_73", run(W["w0000001900040000"], s73, 0x2A73)),
        ("ac_pre_6c", run(W["w1142a817b20ce19c"] + W["w840c3592a0128510"] + W["w40c00748"] + marks, pre6c, 0x2A6C, p5)),
        ("c7077_70", run(W026003F74283CA00 + W["w1142a817b20ce19c"] + marks, PRESET, 0x2A70, p5)),
    ]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(files, 1):
            K.write(out, name, w)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out250"))
