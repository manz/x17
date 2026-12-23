"""Two-hundred-and-thirtieth round: 1142a817 b20ce19c ..'s e12 step in the sequence's state, and e3 on the taken
return jumps.

Kit 229: in sequence 1142a817 b20ce19c .. takes e12 0 -> 3 (single word, kits 224 / 225: + 1).  The state the
sequence hands it: A1 0x211, A5 0x210, R1 0x2A70, R3 1, s3 0x1F, e10 0x2A70, e7 4, e12 0.  s_full
sets that before 1142a817 b20ce19c .. alone; each other s_ file puts one of them back to the frame's value.
Kit 216's frame shape (R 0, the state, p prog; the word; e11 <- e12; markers; readout at 0x180).
And e3 (0x480 at 0x1786, 0x480 + offset at the next f2200c8b) has no writer among the words run
untaken; in the program 484009eb's jmp and 043cd808's br are taken.  t_ab9 / t_b08 take them with their
real slots (40240aa7, 40000005; 40000005, 40000005), landing on e11 <- e12 and a jump to the readout; Rk = 0x10
k, band state (e3 0x480, e7 4, e12 0x123, e10 0); p prog without p2 / with p1.  Read 276 bytes.
  s_full  s_a1  s_r1  s_r3  s_s3  s_e10  s_e12
  t_ab9   t_b08

    python3 -I mk230.py [OUTDIR]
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
from mk212 import PROG_P  # noqa: E402
from mk214 import inc  # noqa: E402
from mk215 import WORDS  # noqa: E402
from mk220 import E11_E12  # noqa: E402
from mk224 import BAND  # noqa: E402

OUT = 0x180
SEQ_STATE = {
    "a1": "lda A1, #0x211", "a5": "lda A5, #0x210", "r1": "rimm R1, #0x2a70", "r3": "rimm R3, #1",
    "s3": "ldi s3, #0x1f", "e10": "lde e10, #0x2a70", "e7": "lde e7, #4", "e12": "lde e12, #0",
}
BACK = {"e12": "lde e12, #0x123"}


def pad(w):
    return w + [K.NOP] * (OUT - len(w)) + readout()


def single(word, over):
    pre = ["rimm R%d, #0" % k for k in range(1, 16)] + list(over) + [*mk180.p_lines(0, PROG_P)]
    w = K.seeds() + K.asm(*pre) + [K.NOP, K.NOP] + word + [E11_E12] + [inc(k) for k in range(1, 5)]
    return pad(w + jmp17(OUT - len(w)))


def setup(ps):
    pre = ["rimm R%d, #%d" % (k, 0x10 * k) for k in range(1, 16)] + list(BAND) + [*mk180.p_lines(0, ps)]
    return K.seeds() + K.asm(*pre) + [K.NOP, K.NOP]


def taken_fwd(word, slots, off, ps):
    """word at q jumps to q + off; the landing copies e12 and jumps to the readout."""
    w = setup(ps) + [word] + slots
    q = len(w) - 1 - len(slots)
    w += [K.NOP] * (q + off - len(w))
    w += [E11_E12]
    return pad(w + jmp17(OUT - len(w)))


def taken_back(word, slots, back, ps):
    """word at q jumps to q - back; the landing (placed first) copies e12 and jumps to the readout."""
    w = setup(ps)
    skip = len(w)
    w += [0] * 3  # jmp over the landing, filled below
    land = len(w)
    w += [E11_E12]
    w += jmp17(OUT - len(w))
    q = land + back
    w += [K.NOP] * (q - len(w)) + [word] + slots + [K.NOP] * 4
    w[skip:skip + 3] = jmp17(q - skip)
    assert len(w) <= OUT
    return pad(w)


def main(out):
    os.makedirs(out, exist_ok=True)
    w1777 = dict(WORDS)["w1142a817b20ce19c"]
    full = tuple(SEQ_STATE.values())
    files = [("s_full", single(w1777, full))]
    for k in ("a1", "r1", "r3", "s3", "e10", "e12"):
        over = tuple(v for n, v in SEQ_STATE.items() if n != k) + ((BACK[k],) if k in BACK else ())
        files.append(("s_" + k, single(w1777, over)))
    no_p2 = tuple(k for k in PROG_P if k != 2)
    files += [
        ("t_ab9", taken_fwd(0x484009EB, [0x40240AA7, 0x40000005], 0x4F, no_p2)),
        ("t_b08", taken_back(0x043CD808, [0x40000005, 0x40000005], 0x65, PROG_P)),
    ]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(files, 1):
            K.write(out, name, w)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out230"))
