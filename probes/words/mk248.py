"""Two-hundred-and-forty-eighth round: the body of 0x1777's repeat in the program.

Kit 247: 0x1777 on p5 repeats what follows it e14 + 1 times (e14 going in); with one-syllable
markers the body was the first two, so it is two syllables or two bundles.  In the program the
next two bundles are 0x177A (2 syllables: e10 <- e12 + R1, A1 += 1) and 0x177C (stores s3 at
Y[e10]).  0x1777 alone with p5 set (p prog + p5), e14 2, e12 0, R1 0x2A70, s3 0x55, e10 4, then
words, then twelve one-syllable markers (R2, R4 .. R10, R12 .. R15).  Kit 243's frame.
Read 276 bytes.
  a_mark      0x177A, markers; read 0x2A70.  A1 (0x210 seeded) + 3 and R2 1: the body is 0x177A
              alone (2 syllables); A1 + 3 and R2 3: two bundles
  ac_70       0x177A, 0x177C, markers; read 0x2A70
  ac_71       the same; read 0x2A71
  ac_72       the same; read 0x2A72
  ac_73       the same; read 0x2A73
  chain6_75   kit 243's chain, preset e10 6 (a width-6 band); read 0x2A75

    python3 -I mk248.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk212 import PROG_P, W1770  # noqa: E402
from mk214 import inc  # noqa: E402
from mk215 import WORDS  # noqa: E402
from mk243 import PRESET, run  # noqa: E402
from mk246 import MARKS  # noqa: E402

W = dict(WORDS)
ST = ("lde e14, #2", "lde e12, #0", "lde e10, #4", "rimm R1, #0x2a70", "ldi s3, #0x55")


def main(out):
    os.makedirs(out, exist_ok=True)
    marks = [inc(k) for k in MARKS]
    p5 = tuple(sorted(PROG_P + (5,)))
    ac = W["w1777"] + W["w177a"] + W["w177c"] + marks
    files = [("a_mark", run(W["w1777"] + W["w177a"] + marks, ST, 0x2A70, p5))]
    files += [("ac_%x" % (a & 0xFF), run(ac, ST, a, p5)) for a in (0x2A70, 0x2A71, 0x2A72, 0x2A73)]
    chain = W1770 + W["w1773"] + W["w1777"] + W["w177a"] + W["w177c"]
    files.append(("chain6_75", run(chain, PRESET + ("lde e10, #6",), 0x2A75)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(files, 1):
            K.write(out, name, w)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out248"))
