"""Six-hundred-and-fourteenth round: the transform's headroom scan run whole, AAC 0x1D7D to 0x1D9D.

  b<n>_<i>    the block over n words at A5, the largest PEAKS[i], its place moving with i; R7 0x10.
  one_<e>_<s> 0x1D84 alone with e5 = e and s1 = +/- 0x300: |s1|, the count and p2, or a loop.
  pre_<n>     the block's first n bundles over 4 words, up to 0x1D8A.
  cmp_<i>     0x1D75 with s8, s3 = PAIRS[i]: p1 is s8 != s3.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk614.py [OUTDIR]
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

BLOCK = [
    [0x80A00018, 0x01430001, 0x00028000, 0x0C528000],  # 0x1D7D
    [0x8C000017, 0x7802A021, 0xC0054540],  # 0x1D81
    [0x078081D5, 0xC40AA800],  # 0x1D84
    [0x08000808],  # 0x1D86
    [0x8E82AD57, 0x7802A021, 0xC2054540],  # 0x1D87
    [0x478081D0, 0x000101FF],  # 0x1D8A
    [0xC682AD45],  # 0x1D8C
    [0x492B016D],  # 0x1D8D
    [0x08007808],  # 0x1D8E
    [0x40000005],  # 0x1D8F
    [0x40000005],  # 0x1D90
    [0x1CA0004E, 0x50056100],  # 0x1D91
    [0x46808325],  # 0x1D93
    [0x450081C5],  # 0x1D94
    [0x460081C5],  # 0x1D95
    [0x14B20970, 0x84004000],  # 0x1D96
    [0x40000005],  # 0x1D98: a jump over 0x1D9B; taken it arms the halt deadline and the kit parks
    [0x40000005],  # 0x1D99
    [0x40000005],  # 0x1D9A
    [0x2416E010, 0x4E140000],  # 0x1D9B
    [0xC923016D],  # 0x1D9D
]
PEAKS = [0, 0x1234, 0x0FFFFF, 0x100000, 0x200000, 0xF00000, 0xC00000, 0x7FFFFF]
PAIRS = [(1, 0), (1, 1), (0, 1), (0, 0), (0x10000, 0), (0xFFFFFF, 1)]
BASE = 0x480


def frame(words, x=(), ops=(), s=(), p=0):
    head = mk459.plant(list(x)) + C.seeds(False) + (K.asm(*ops) if ops else [])
    for k, v in s:
        head += K.asm(*K.load24(k, v))
    body, _ = C.dump_a()
    return ENABLE + DELAY + head + K.asm(*K.p_all(p)) + [K.NOP] + words + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def flat(words):
    return [x for w in words for x in w]


def rows():
    out = []
    for n in (1, 2, 3, 7):
        for i, v in enumerate(PEAKS):
            x = [(BASE + k, v if k == i % n else 0x11 * (k + 1)) for k in range(n + 2)]
            out.append(("b%d_%d" % (n, i), frame(flat(BLOCK), x, ("lda A5, #%#x" % BASE, "lde e6, #%d" % n, "rimm R7, #0x10"))))
    for e in (0, 1, 2, 5):
        for t, v in (("p", 0x300), ("m", 0xFFFD00)):
            out.append(("one_%d_%s" % (e, t), frame(BLOCK[2], (), ("lde e5, #%d" % e,), ((1, v),))))
    x = [(BASE + k, 0xFFF000 - 0x100 * k) for k in range(6)]
    out += [("pre_%d" % n, frame(flat(BLOCK[:n]), x, ("lda A5, #%#x" % BASE, "lde e6, #4"))) for n in range(1, 6)]
    return out + [("cmp_%d" % i, frame([0x449A416D], (), (), ((8, a), (3, b)))) for i, (a, b) in enumerate(PAIRS)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out614"))
