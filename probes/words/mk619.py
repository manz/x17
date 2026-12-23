"""Six-hundred-and-nineteenth round: the short-window band edges, scaled by the group's length: the words
of 5804dd46 to 08000017 800709a8 ...

  <q>_S_P     one word, seeds S (A, B), p all P.  Its jumps, 00800016 00b70158 .. and 08000017 800709a8 .., cut the dump on p1.
  k<q>_<p>    00800016 00b70158 .. and 08000017 800709a8 .. with p<p> alone set, then a sled of ldi.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk619.py [OUTDIR]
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

WORDS = """ea400110ac06000d ea400110 ac06000d
40200d67 40200d67
40281767 40281767
40003fe9 40003fe9
40281a67 40281a67
e0000010a606cac0 e0000010 a606cac0
00000010ac56e0e0 00000010 ac56e0e0
000000190002a060 00000019 0002a060 330000c4 ce000400
422f01a7 422f01a7
422d01e7 422d01e7
00021813256e5500 00021813 256e5500
0004e953258c5900 0004e953 258c5900
402c5547 402c5547
44002149 44002149
402d1587 402d1587
40003549 40003549
00823a9601050105 00823a96 01050105 80000100
000000190002a37042000082 00000019 0002a370 42000082 d4000900
502c4447 502c4447
0000001800040180d8f00774 00000018 00040180 d8f00774 9c000000
40a000e701 40a000e7
40ae41a7 40ae41a7
40ac41e7 40ac41e7
402c5d87 402c5d87
40003dc902 40003dc9
0080001600b70158 00800016 00b70158 81ffef00
000000190002a37022000082 00000019 0002a370 22000082 d4000900
08000017800709a8 08000017 800709a8 61f57804"""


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
        if q in ("0080001600b70158", "08000017800709a8"):
            for k in range(0, 6):
                yield "k%s_%d" % (q, k), sled(w, k)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out619"))
