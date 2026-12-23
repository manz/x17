"""Six-hundredth round: what the inverse transform stores in X.

Kit 598 read the registers after each word; this one reads X.  The same nine loops and frames, run
for one round and for two, then X read back beside every pointer the loop steps.
  <loop>1 / <loop>2: one round, two rounds.  <loop>0: no round (the plants, a check).
Slot k is X:[cells(loop)[k]], 24 bits.  000000e2 00000110 ..'s loop also plants and reads 0x480 + the bit-reversed
index (0x500, 0x580, 0x700, 0x780).  Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk600.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
import mk459  # noqa: E402
import mk598  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk574 import DELAY  # noqa: E402

FIXED = {0x1, 0x31, 0x1343, 0x13C7, 0x1485}  # pointers no loop steps
EXTRA = {"c": [0x0, 0x1, 0x2], "e": [a + d for a in (0x500, 0x580, 0x700, 0x780) for d in (0, 1)]}
SLOTS = 71


def cells(k):
    f = mk598.LOOPS[k]
    got = list(dict.fromkeys(f["X"] + EXTRA.get(k, [])))
    ptrs = [a for a in dict.fromkeys(f["A"]) if a and a not in FIXED]
    for d in (0, 1, -1, 2, -2, 3, 4, -3, -4):
        got += [a + d for a in ptrs if a + d >= 0 and a + d not in got]
        got = list(dict.fromkeys(got))
    return sorted(got[:SLOTS])


def rows():
    for k in mk598.LOOPS:
        words = [x for w in mk598.LOOPS[k]["words"] for x in w]
        plants = mk459.plant([(a, mk598.value(1, a)) for a in cells(k)])
        body = []
        for i, a in enumerate(cells(k)):
            body += K.asm("lda A13, #%#x" % a) + [K.NOP] + K.asm("dld s9, A13, s0, e0") + [K.NOP] + K.out_s(9, i)
        body += C.marker(SLOTS)
        for n in range(3):
            yield "%s%d" % (k, n), (ENABLE + DELAY + plants + mk598.frame(k) + words * n + [K.NOP] * 3 + body
                                    + K.asm("x17.halt") * 0x200)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as st:
                st.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out600"))
