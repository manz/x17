"""Two-hundred-and-forty-second round: 0x177C, 0x177D or its slots fill the band.

Kit 241: no cut up to 0x177A fills Y:0x2A70 .. 0x2A73; kit 240's whole pass did.  0x177C
(40c00748) showed nothing in every register kit, as a store-only word would.  Kit 240's frame:
plant 0x1234 at 0x2A70 .. 0x2A75, a sequence, read one address back with 0xB23.  The s_ files
run 0x177C alone after the planting, state as listed, p prog.  Read 276 bytes.
  c177c_71 c177c_73   0x1765 .. 0x177C
  c177d_71            0x1765 .. 0x177D (f15 10), its slots nops
  s_71                0x177C alone: e10 0x2A73, e12 3, e7 4, R1 0x2A70, s3 0x55; read 0x2A71
  s_74                0x177C alone: e10 0x2A75, e12 1, e7 2, R1 0x2A74, s3 0x55; read 0x2A74

    python3 -I mk242.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk240  # noqa: E402
from mk212 import W1770  # noqa: E402
from mk215 import WORDS  # noqa: E402
from mk216 import M177D  # noqa: E402
from mk220 import SEQ  # noqa: E402

W = dict(WORDS)
TO_177C = SEQ + W1770 + W["w1773"] + W["w1777"] + W["w177a"] + W["w177c"]


def single(state, addr):
    """0x177C after the planting, with the state given as asm lines."""
    mk240.STATE = tuple(state)
    mk240.SEQ_ALL = W["w177c"]
    return mk240.frame(addr)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = []
    mk240.SEQ_ALL = TO_177C
    files += [("c177c_71", mk240.frame(0x2A71)), ("c177c_73", mk240.frame(0x2A73))]
    mk240.SEQ_ALL = TO_177C + M177D + [K.NOP] * 3
    files.append(("c177d_71", mk240.frame(0x2A71)))
    st = ("lde e10, #0x2a73", "lde e12, #3", "lde e7, #4", "rimm R1, #0x2a70", "ldi s3, #0x55")
    files.append(("s_71", single(st, 0x2A71)))
    st = ("lde e10, #0x2a75", "lde e12, #1", "lde e7, #2", "rimm R1, #0x2a74", "ldi s3, #0x55")
    files.append(("s_74", single(st, 0x2A74)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(files, 1):
            K.write(out, name, w)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out242"))
