"""Two-hundred-and-twenty-ninth round: e3's writer, and where the sequence adds e12's +2.

Kit 228: 0x1765 .. 0x1786 in sequence gave silicon's e12 3 / e10 0x2A73 (single words: 1 /
0x2A71), the gap opening between 0x176E (e12 0) and 0x1777 (e12 3); e3 stayed 0x480.  Every word
that watched e3 with R seeded (kit 227) left it alone, but 0x177D, 0xAB9's jmp and 0xB08's br were
never run with R seeded: an "e3 += Rk" there read as nothing.  r_* files are kit 227's frame (Rk
= 0x10 k, band state e3 0x480 / e7 4 / e12 0x123 / e10 0; the word; e11 <- e12; four markers;
readout) with p as listed; cut_* are kit 228's frame.  Read 276 bytes.
  r_177d     0x177D (f15 10), p prog
  r_ab9      0xAB9 484009eb, p prog (p2 set: falls through)
  r_b08      0xB08 043cd808, p prog without p1 (falls through)
  cut_1770   0x1765 .. 0x1770, program state
  cut_1773   0x1765 .. 0x1773, program state

    python3 -I mk229.py [OUTDIR]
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
from mk212 import PROG_P, W1770  # noqa: E402
from mk214 import OUT, inc  # noqa: E402
from mk215 import WORDS  # noqa: E402
from mk216 import M177D  # noqa: E402
from mk220 import E11_E12, SEQ  # noqa: E402
from mk224 import BAND  # noqa: E402
from mk228 import frame as frame228  # noqa: E402


def frame(word, ps):
    pre = ["rimm R%d, #%d" % (k, 0x10 * k) for k in range(1, 16)] + list(BAND) + [*mk180.p_lines(0, ps)]
    w = K.seeds() + K.asm(*pre) + [K.NOP, K.NOP] + word + [E11_E12] + [inc(k) for k in range(1, 5)]
    w += jmp17(OUT - len(w))
    assert len(w) <= OUT
    return w + [K.NOP] * (OUT - len(w)) + readout()


def main(out):
    os.makedirs(out, exist_ok=True)
    no_p1 = tuple(k for k in PROG_P if k != 1)
    files = (
        ("r_177d", frame(M177D, PROG_P)),
        ("r_ab9", frame([0x484009EB], PROG_P)),
        ("r_b08", frame([0x043CD808], no_p1)),
        ("cut_1770", frame228(SEQ + W1770)),
        ("cut_1773", frame228(SEQ + W1770 + dict(WORDS)["w1773"])),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(files, 1):
            K.write(out, name, w)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out229"))
