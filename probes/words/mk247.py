"""Two-hundred-and-forty-seventh round: the repeat armed at 0x1777.

Kit 246: 0x1770 arms nothing.  Kit 245's marker right after 0x1777 ran 3 times (e14 2 and e12 0
going in; 0x1777 on p5 makes e12 3).  Here 0x1773 (sets p5, e14 - 1) and 0x1777, then twelve
one-syllable markers (R2, R4 .. R10, R12 .. R15 += 1), kit 243's frame, read Y:0x2A70.  Read 276
bytes.
  m_e14_3    e14 3 going in (2 at 0x1777), e12 0
  m_e14_6    e14 6 (5 at 0x1777), e12 0
  m_e12_5    e14 3, e12 5
  m_p5_only  0x1777 alone with p5 set (p prog + p5), e14 2, e12 0

    python3 -I mk247.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk212 import PROG_P  # noqa: E402
from mk214 import inc  # noqa: E402
from mk215 import WORDS  # noqa: E402
from mk243 import PRESET, run  # noqa: E402
from mk246 import MARKS  # noqa: E402

W = dict(WORDS)


def main(out):
    os.makedirs(out, exist_ok=True)
    marks = [inc(k) for k in MARKS]
    chain = W["w1773"] + W["w1777"] + marks
    p5 = tuple(sorted(PROG_P + (5,)))
    files = (
        ("m_e14_3", run(chain, PRESET + ("lde e14, #3",), 0x2A70)),
        ("m_e14_6", run(chain, PRESET + ("lde e14, #6",), 0x2A70)),
        ("m_e12_5", run(chain, PRESET + ("lde e14, #3", "lde e12, #5"), 0x2A70)),
        ("m_p5_only", run(W["w1777"] + marks, PRESET + ("lde e14, #2",), 0x2A70, p5)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(files, 1):
            K.write(out, name, w)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out247"))
