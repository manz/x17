"""Six-hundred-and-fifteenth round: the windowed overlap-add, a run of words.

Packet 4 adds the last block's half to the new one there; x17 missed 88a73804 00c80508 ..'s jump to it.  The frame
is the route's (channel 1) with planted cells round every pointer.
  w<q>      one word of the straight code.  00100002 0000a288 .., 00100002 0000a008 .., 00020002 0000a288 .. and 00020002 0000a008 .. arm the halt deadline
            and are left out.
  <l><n>    the first n words of loop l, p all 0.
  <l>_<c>   loop l whole, p all 1, R1 = R2 = c (its jump goes back to its first word).
  <l>m<c>   the same, then the X cells round the pointers (cells()) in place of the registers.
  t<i>_<p>  00000019 b1000220 .. with R2, A2 = PAIRS[i], p all p.
  u<i>_<p>  22000019 00064214 .. with A1, Y:[e2] = PAIRS[i], p all p.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk615.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
import mk459  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk574 import DELAY  # noqa: E402
from mk598 import value  # noqa: E402

WORDS = [
    (0x04A00012A2501001, [0x04A00012, 0xA2501001]),
    (0x8020001800028000, [0x80200018, 0x00028000, 0x3FD82400, 0x00008080]),
    (0x9C00001606040111, [0x9C000016, 0x06040111, 0x44000000]),
    (0x0CA2A01320000401, [0x0CA2A013, 0x20000401]),
    (0x8000000300000308, [0x80000003, 0x00000308, 0x01480200, 0x10000401, 0x04000000, 0x00940140]),
    (0x0040001604043001, [0x00400016, 0x04043001, 0x40201000]),
    (0x040091C300000000, [0x040091C3, 0x00000000, 0x01400000, 0x80800C03, 0x03FE0001, 0x00100100]),
    (0x000C4252A0120510, [0x000C4252, 0xA0120510]),
    (0x000000020000028000460200080800030006181004881A00, [0x00000002, 0x00000280, 0x00460200, 0x08080003, 0x00061810, 0x04881A00]),
    (0x040091D5A0098800, [0x040091D5, 0xA0098800]),
    (0x0000001840000001, [0x00000018, 0x40000001, 0x3422C108, 0xA0518800]),
    (0x4040024A01, [0x4040024A]),
    (0x0000000300000090, [0x00000003, 0x00000090, 0x00880000, 0x00000C03, 0x007E0000, 0x00500100]),
    (0x840000175802A012, [0x84000017, 0x5802A012, 0xC0524480]),
    (0x8040001800028000, [0x80400018, 0x00028000, 0x3FE82500, 0x00008080]),
    (0x1C00001604040111, [0x1C000016, 0x04040111, 0x44000000]),
    (0x4031280A01, [0x4031280A]),
    (0x00A8000200000010, [0x00A80002, 0x00000010, 0x00080200, 0x00000004, 0x00080000, 0xC00A0200]),
    (0x04AC4252A0100001, [0x04AC4252, 0xA0100001]),
    (0x8040001602043000, [0x80400016, 0x02043000, 0x40201000]),
    (0x040091D5A009880001, [0x040091D5, 0xA0098800]),
    (0x04AC2252A0110511, [0x04AC2252, 0xA0110511]),
    (0x000000020000028000460200080800030006181004481A00, [0x00000002, 0x00000280, 0x00460200, 0x08080003, 0x00061810, 0x04481A00]),
    (0x048091D5A0098800, [0x048091D5, 0xA0098800]),
]
LOOPS = {
    "a": [  # 100c4252 a2721d12
        [0x100C4252, 0xA2721D12],
        [0x80000003, 0x1FF80280, 0xB0040400, 0x08100002, 0x00001808, 0x04B44040],
        [0x00200018, 0x00005000, 0x00480442, 0xC0500001],
        [0x480089C5],
    ],
    "b": [  # 840c2252 a2709d10
        [0x840C2252, 0xA2709D10],
        [0xC0000003, 0x1FF80280, 0xB0460400, 0x08080003, 0x00001808, 0x04744040],
        [0x00200018, 0x00005000, 0x00420442, 0xC0500001],
        [0x480089C5],
    ],
    "c": [  # 04ac2252 a2711d11
        [0x04AC2252, 0xA2711D11],
        [0x00000003, 0x1FF80281, 0xB0080400, 0x08080004, 0x00001808, 0x04744040],
        [0x00000002, 0x0000A000, 0x00020442, 0x00000001, 0x00042808, 0x00004200],
        [0x480089C5],
    ],
    "d": [  # 04ac2252 a2711d11
        [0x04AC2252, 0xA2711D11],
        [0xC0000003, 0x1FF80280, 0xB0460400, 0x08080003, 0x00001808, 0x04744040],
        [0x00000002, 0x0000A000, 0x00020242, 0x00000001, 0x00042810, 0x00004200],
        [0x488089C5],
    ],
}
TEST = [0x00000019, 0xB1000220, 0x00002000, 0x21A10001]
SEQ = [0x22000019, 0x00064214, 0x884B2008, 0x25E08002]
E = [0x14E8, 0x14F2, 0x1A00, 0x109A, 0x1800, 0x2A, 0x7, 0x100, 0x31, 0x5, 0xC, 0xFFFF, 0x6, 0xD, 0x9]
R = [0x0, 0x4FF, 0x100, 0x4, 0xC, 0x109D, 0xB, 0xFFFF, 0x38, 0xE, 0x400, 0x1, 0x2, 0x3, 0x26]
A = [0x880, 0x10, 0x240, 0xC7F, 0xCFF, 0xA7F, 0xF01, 0xF11, 0x1461, 0x24C, 0xD10, 0x10FE, 0xD20, 0x1470, 0xD30]
PAIRS = [(0, 0), (1, 0), (0, 1), (1, 1), (2, 0), (0, 2), (0x8000, 0), (0x3002, 5)]
SLOTS = 71


def big(space, a):
    """mk598's value at an eighth, so that a sum does not clip."""
    return (((value(space, a) ^ 0x800000) - 0x800000) >> 3) & 0xFFFFFF


def cells(down=4, up=5):
    """The cells round A1 to A5 first, then round the rest."""
    got = [a + d for a in A[:5] for d in range(-down, up)]
    got += [a + d for d in (0, 1, -1) for a in A[5:]]
    return sorted(dict.fromkeys(got[:SLOTS]))


def frame(r=None, p=0, set_=(), ys=True):
    f = {("e", i): v for i, v in enumerate(E, 1)}
    f.update({("R", i): v for i, v in enumerate(R, 1)})
    f.update({("A", i): v for i, v in enumerate(A, 1)})
    if r is not None:
        f.update({("R", 1): r, ("R", 2): r})
    f.update(dict(set_))
    w = mk459.plant([(x, big(1, x)) for x in cells()])
    for a in [b + d for b in (0x1A00, 0x14E8, 0x1800) for d in range(-5, 4)] if ys else ():
        w += K.asm(*K.load24(9, value(2, a) & 0x7FFF)) + K.store(9, a) + [K.NOP]
    op = {"e": "lde e%d, #%#x", "R": "rimm R%d, #%#x", "A": "lda A%d, #%#x"}
    w += K.asm(*(op[c] % (i, v) for (c, i), v in f.items()))
    for i in (*range(1, 13), 14, 15):
        w += K.asm(*K.load24(i, big(3, i)))
    return ENABLE + DELAY + w + K.asm("ldi s13, #0x5A5A") + K.asm(*K.p_all(p)) + [K.NOP]


def close(words, body=None):
    return words + [K.NOP] * 3 + (body or C.dump_a()[0]) + K.asm("x17.halt") * 0x200


def memory():
    body = []
    for i, a in enumerate(cells()):
        body += K.asm("lda A13, #%#x" % a) + [K.NOP] + K.asm("dld s9, A13, s0, e0") + [K.NOP] + K.out_s(9, i)
    return body + C.marker(SLOTS)


def rows():
    for q, w in WORDS:
        yield "w%04x" % q, frame() + close(w)
    for k, ws in LOOPS.items():
        for n in range(1, len(ws) + 1):
            yield "%s%d" % (k, n), frame() + close([x for w in ws[:n] for x in w])
        whole = [x for w in ws for x in w]
        for c in (0, 1, 2, 3):
            yield "%s_%d" % (k, c), frame(c, 1) + close(whole)
            yield "%sm%d" % (k, c), frame(c, 1) + close(whole, memory())
    for i, (u, v) in enumerate(PAIRS):
        for p in (0, 1):
            yield "t%d_%d" % (i, p), frame(None, p, {("R", 2): u, ("A", 2): v}, False) + close(TEST)
            cell = K.asm(*K.load24(9, v)) + K.store(9, 0x109A) + [K.NOP]
            yield "u%d_%d" % (i, p), cell + frame(None, p, {("e", 2): 0x109A, ("A", 1): u}, False) + close(SEQ)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out615"))
