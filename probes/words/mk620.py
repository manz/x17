"""Six-hundred-and-twentieth round: how the short windows leave 20000019 49e803a9 .., and the group loop's head,
0000000f a0204010 to 80a42eac, before mk619's words.

  <q>_S_P     one word, seeds S (A, B), p all P.
  k<q>_<p>    20000019 49e803a9 .. and 0005da93 284cc500 with p<p> alone set (0: none), then a sled of ldi: a jump loses it.
  z_<r>       20000019 49e803a9 .., seeds A, register r = 0.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk620.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
import mk616 as M  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk574 import DELAY  # noqa: E402

WORDS = """2000001949e803a9 20000019 49e803a9 00000000 e4000001
0005da93284cc500 0005da93 284cc500
c015641040140129 c0156410 40140129
40200667 40200667
0000000fa0204010 0000000f a0204010
02200110a556000c 02200110 a556000c
50a6a0040002a503 50a6a004 0002a503 000000c2 00500000 00000000 41000000
80112ccb 80112ccb
21510017171000c0 21510017 171000c0 40000110
0b4d40522b580040 0b4d4052 2b580040
508600041fc8052b 50860004 1fc8052b 10000000 00000000 00000000 01000000
404006c8 404006c8
44240447 44240447
001564104014010d 00156410 4014010d
4040064801 40400648
8011244b 8011244b
80a42eac 80a42eac
40601647 40601647
02c02012a0000001 02c02012 a0000001
4162a007 4162a007
0000000fa0200810 0000000f a0200810
80a42eac01 80a42eac"""


def sled(words, on):
    head = C.seeds(False) + K.asm(*K.p_all(0)) + K.asm(*K.p_all(1, [i for i in range(1, 16) if i != on]))
    marks = K.asm(*["ldi s%d, #%#x" % (i, 0x700 + i) for i in range(1, 13)])
    return ENABLE + DELAY + head + [K.NOP] + words + M.close(marks + C.dump_a()[0])


def rows():
    words = [(q, [int(x, 16) for x in w]) for q, *w in (r.split() for r in WORDS.splitlines())]
    for q, w in words:
        for s in "AB":
            for p in (0, 1):
                yield "%s_%s_%d" % (q, s, p), M.single(w, s == "B", p)
    for q, w in words:
        if q in ("2000001949e803a9", "0005da93284cc500"):
            for k in range(0, 16):
                yield "k%s_%d" % (q, k), sled(w, k)
    for r in ("s1", "e2", "e3", "R2", "R4", "R8", "A8", "A12"):
        op = {"s": "ldi", "e": "lde", "R": "rimm", "A": "lda"}[r[0]]
        yield "z_" + r, M.single(words[0][1], False, 0, ("%s %s, #0" % (op, r),))


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out620"))
