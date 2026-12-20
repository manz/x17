"""Two-hundred-and-forty-fourth round: what 0x177C's fill depends on.

Kit 243: 0x1770, 0x1773, 0x1777, 0x177A, 0x177C from a preset band state fill Y:0x2A70 .. 0x2A73
(not 0x2A75); 0x1770 + 0x177C alone don't reach 0x2A71; 0x177C alone (with p5, e14 0xFFFF) stores
nothing.  Kit 243's frame and preset (e7 4, e10 4, e12 0, e14 0, R1 0x2A70, R11 0, s3 0x55, p
prog).  Read 276 bytes.
  pair_70       0x1770, 0x177C; read 0x2A70
  s_e14_71      0x177C alone, e14 3, e10 0x2A73, e12 3, R1 0x2A70, s3 0x55; read 0x2A71
  s_e14_70      the same; read 0x2A70
  no1773_71     the chain without 0x1773; read 0x2A71
  no1777_71     the chain without 0x1777; read 0x2A71
  no177a_71     the chain without 0x177A; read 0x2A71

    python3 -I mk244.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk212 import W1770  # noqa: E402
from mk215 import WORDS  # noqa: E402
from mk243 import PRESET, run  # noqa: E402

W = dict(WORDS)


def main(out):
    os.makedirs(out, exist_ok=True)
    w73, w77, w7a, w7c = W["w1773"], W["w1777"], W["w177a"], W["w177c"]
    single = ("lde e14, #3", "lde e10, #0x2a73", "lde e12, #3", "rimm R1, #0x2a70", "ldi s3, #0x55")
    files = (
        ("pair_70", run(W1770 + w7c, PRESET, 0x2A70)),
        ("s_e14_71", run(w7c, single, 0x2A71)),
        ("s_e14_70", run(w7c, single, 0x2A70)),
        ("no1773_71", run(W1770 + w77 + w7a + w7c, PRESET, 0x2A71)),
        ("no1777_71", run(W1770 + w73 + w7a + w7c, PRESET, 0x2A71)),
        ("no177a_71", run(W1770 + w73 + w77 + w7c, PRESET, 0x2A71)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(files, 1):
            K.write(out, name, w)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out244"))
