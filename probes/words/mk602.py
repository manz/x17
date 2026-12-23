"""Six-hundred-and-second round: the counts of the block shifts, and 4035700a's s4 store.

s3 is the count of b4000017 b802a016 ..'s right shifts and (kit 601: its values saturate) of 000000e2 00000110 ..'s left ones.
  l7_<n> / l8_<n>: kit 601's small values, 000000e2 00000110 ..'s first 7 / 8 words, s3 = COUNTS[n]: 0e000018 6804e800 ..'s s8
    and the next 000000e2 00000110 ..'s s2.
  a_<n>: b4000017 b802a016 ..'s first 4 words, s3 = COUNTS[n]: s2, s8, s4 shifted.
  m<k>: 4035700a's first k words, then kit 600's readout: which one stores s4.
  t<k>: the k words from 0x1D06 in the same frame, the same readout.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk602.py [OUTDIR]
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
import mk600  # noqa: E402
import mk601  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk574 import DELAY  # noqa: E402

COUNTS = (0, 1, 3, 5, 0xB, 0x13, 0x17, 0x18, 0x20, 0x32, 0x3F, 0x40, 0x100, 0xFFFFFF, 0xFFFFFD, 0xFFFFED)
D06 = [[0x38000012, 0xA0070557], [0xA4000017, 0x2002A004, 0xC0005C01],
       [0x00000002, 0x00002000, 0x008002E4, 0x001840A8, 0x40120300, 0x09010201]]


def flat(words):
    return [x for w in words for x in w]


def small_frame():
    head = mk459.plant([(a, mk601.small(1, a)) for a in mk601.REV]) + mk598.frame("e")
    for i in (*range(1, 13), 14, 15):
        head += K.asm(*K.load24(i, mk601.small(3, i)))
    return head + K.asm("ldi s13, #0x5A5A") + [K.NOP]


def count(v):
    return K.asm(*K.load24(3, v)) + K.asm("ldi s13, #0x5A5A") + [K.NOP]


def memory(run):
    at = mk600.cells("b")
    body = []
    for i, a in enumerate(at):
        body += K.asm("lda A13, #%#x" % a) + [K.NOP] + K.asm("dld s9, A13, s0, e0") + [K.NOP] + K.out_s(9, i)
    head = mk459.plant([(a, mk598.value(1, a)) for a in at]) + mk598.frame("b")
    return (ENABLE + DELAY + head + run + [K.NOP] * 3 + body + C.marker(mk600.SLOTS)
            + K.asm("x17.halt") * 0x200)


def rows():
    e, a, b = (mk598.LOOPS[k]["words"] for k in "eab")
    head = small_frame()
    for n in (7, 8):
        for i, v in enumerate(COUNTS):
            yield "l%d_%02d" % (n, i), mk601.finish(head + count(v), flat((e * 2)[:n]))
    for i, v in enumerate(COUNTS):
        yield "a_%02d" % i, mk601.finish(mk598.frame("a") + count(v), flat(a[:4]))
    for n in range(5):
        yield "m%d" % n, memory(flat(b[:n]))
    for n in range(1, 4):
        yield "t%d" % n, memory(flat(D06[:n]))


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as st:
                st.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out602"))
