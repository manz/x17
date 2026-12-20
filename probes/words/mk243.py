"""Two-hundred-and-forty-third round: what arms 0x177C's band fill.

Kit 242: 0x177C (40c00748) fills Y:0x2A70 .. 0x2A73 with 0x1F in the 0x1765 .. sequence, but
alone (p prog, e10 0x2A73, s3 0x55) stores nothing.  0x1770 hung kits 212 / 213 in the readout
frame: a hardware loop it arms, ending at 0x177C, fits both.  Kit 240's frame (plant 0x1234 at
0x2A70 .. 0x2A75, words, read one address back with 0xB23), state as listed.  Read 276 bytes.
  s_p5      0x177C alone, s_71's state + p5 and e14 0xFFFF; read 0x2A71
  r_71      0x1770, 0x1773, 0x1777, 0x177A, 0x177C from preset state (e7 4, e10 4, e12 0, e14 0,
            R1 0x2A70, R11 0, s3 0x55); read 0x2A71
  r_73      the same; read 0x2A73
  r_75      the same; read 0x2A75 (past a width-4 band)
  pair_71   0x1770 then 0x177C only, the same state; read 0x2A71

    python3 -I mk243.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk240  # noqa: E402
from mk212 import PROG_P, W1770  # noqa: E402
from mk215 import WORDS  # noqa: E402

W = dict(WORDS)
PRESET = ("lde e7, #4", "lde e10, #4", "lde e12, #0", "lde e14, #0", "rimm R1, #0x2a70",
          "rimm R11, #0", "ldi s3, #0x55")


def run(words, state, addr, ps=PROG_P):
    mk240.STATE = tuple(state)
    mk240.SEQ_ALL = words
    mk240.PROG_P = ps
    return mk240.frame(addr)


def main(out):
    os.makedirs(out, exist_ok=True)
    p5 = tuple(sorted(PROG_P + (5,)))
    s71 = ("lde e10, #0x2a73", "lde e12, #3", "lde e7, #4", "rimm R1, #0x2a70", "ldi s3, #0x55",
           "lde e14, #-1")
    band = W1770 + W["w1773"] + W["w1777"] + W["w177a"] + W["w177c"]
    files = (
        ("s_p5", run(W["w177c"], s71, 0x2A71, p5)),
        ("r_71", run(band, PRESET, 0x2A71)),
        ("r_73", run(band, PRESET, 0x2A73)),
        ("r_75", run(band, PRESET, 0x2A75)),
        ("pair_71", run(W1770 + W["w177c"], PRESET, 0x2A71)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(files, 1):
            K.write(out, name, w)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out243"))
