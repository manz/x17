"""Two-hundred-and-twenty-fifth round: the rest of the band step, and 1c833543 00000140 ..'s loop body.

Silicon per pass: e12 += width (3, 7, .., 0x3FF) and e3 += width (0x480 -> 0x880), between f2200c8b
and the next 404003aa.  Kit 224: 1142a817 b20ce19c .. adds 1 to e12 with R2 .. R15 0 in the frame, nothing in
026003f7 4283ca00 .. to 42ed60e7 touches e3.  Here 1142a817 b20ce19c .. with Rk distinct, and the return side of the pass
(484009eb jmp, its slot 40240aa7, 043cd808 br, 406cc0a7) under the band state (e3 0x480, e7 4, e12 0x123,
e10 0), each then rop e11 <- e12 (40201787).  043cd808's br is on p1, so it runs with p1 clear.
And 1c833543 00000140 .. loops on itself (1437) over its two slots, d4054e10 e01c63b0 d4054e10 e01c63b0 and 0xB23
(40002629): the pair runs once, x17's state at d4054e10 e01c63b0 (e1 0x3FB, e8 0x2A72, e9 0x3FD, e2 0x2A70,
p0, p3..p6, p8, p10, p12..p14).  Kit 216's frame.  Read 276 bytes.
  r1777_lo     1142a817 b20ce19c .., e12 0x123, Rk 0x10 k for k 1 .. 7
  r1777_hi     1142a817 b20ce19c .., e12 0x123, Rk 0x10 k for k 8 .. 15
  s_ab9        484009eb, band state, p prog
  s_aba        40240aa7, band state
  s_b08        043cd808, band state, p prog without p1
  s_aa3        406cc0a7, band state
  b21          d4054e10 e01c63b0 + 0xB23, x17's state there

    python3 -I mk225.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk212 import PROG_P  # noqa: E402
from mk215 import WORDS  # noqa: E402
from mk216 import frame  # noqa: E402
from mk218 import P_0000000300340108  # noqa: E402
from mk220 import E11_E12  # noqa: E402
from mk224 import BAND  # noqa: E402

WD4054E10E01C63B0 = [0xD4054E10, 0xE01C63B0, 0x40002629]
B21_STATE = ("lde e1, #0x3fb", "lde e8, #0x2a72", "lde e9, #0x3fd", "lde e2, #0x2a70")


def main(out):
    os.makedirs(out, exist_ok=True)
    lo = tuple("rimm R%d, #%d" % (k, 0x10 * k) for k in range(1, 8))
    hi = tuple("rimm R%d, #%d" % (k, 0x10 * k) for k in range(8, 16))
    w1777 = dict(WORDS)["w1142a817b20ce19c"] + [E11_E12]
    no_p1 = tuple(k for k in PROG_P if k != 1)
    files = (
        ("r1142a817b20ce19c_lo", frame(w1777, over=("lde e12, #0x123",) + lo)),
        ("r1142a817b20ce19c_hi", frame(w1777, over=("lde e12, #0x123",) + hi)),
        ("s_ab9", frame([0x484009EB, E11_E12], ps=PROG_P, over=BAND)),
        ("s_aba", frame([0x40240AA7, E11_E12], ps=PROG_P, over=BAND)),
        ("s_b08", frame([0x043CD808, E11_E12], ps=no_p1, over=BAND)),
        ("s_aa3", frame([0x406CC0A7, E11_E12], ps=PROG_P, over=BAND)),
        ("d4054e10e01c63b0", frame(WD4054E10E01C63B0, ps=P_0000000300340108, over=B21_STATE)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(files, 1):
            K.write(out, name, w)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out225"))
