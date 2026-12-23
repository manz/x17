"""Five-hundred-and-seventy-third round: the Huffman block: the stream words, the AND, the far jumps.

6a000019 000a0215 .., 00800410 84044000 and 00800410 82024000 are cut with the stream on (569) and fall through with it off (572): stream
reads, the last two only with their p clear.  Each row has its own stream; pat, ff, esc and one are
mk572's, zero is 00, alt 55.
  s<qqq>_<p><s>: the word (181d is 00800410 8a0a4000's), p all p, stream s, then mk312's getb8 probe into A15 and
  kit 463's dump.
  t<qqq>_<n>_<s>: the same with p clear, n times in a row (n 2 .. 3).
  a<qqq>_<x><y>: s2 = s1 = x, s3 = y, the word: is it s <- s & s3, p <- result 0?
  l<qqq>_<f>: the jump taken (p1 set), halts up to its landing, then mk572's store + halt blocks with
  the first at q + 4 * S1[12:0] + f - 1.  Cell 0 is 0123 where the first block is the landing.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk573.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PROBE  # noqa: E402
from mk568 import WORDS  # noqa: E402
from mk572 import STREAMS  # noqa: E402

W = dict(WORDS, **{"008004108a0a4000": [0x00800410, 0x8A0A4000], "05d91bb084004000": [0x05D91BB0, 0x84004000]})
ST = dict(STREAMS, zero=b"\x00" * 256, alt=b"\x55" * 256)
READS, PAIRS = ("6a000019000a0215", "0080041084044000", "0080041082024000", "008004108a0a4000"), ((5, 1), (4, 1), (2, 4), (6, 3))


def read(w, p):
    return ENABLE + mk463.kit(w + [K.NOP] * 3 + PROBE, False, p)


def landing(w, f):
    pre = K.seeds() + K.asm(*K.p_all(0), "x18.pset p1") + [K.NOP] * 2 + [0x44000006 | 0x700 << 5] + [K.NOP] * 2
    halt = K.asm("x17.halt")
    gap = 4 * (w[1] & 0x1FFF) + f - 1 - len(w) - 2
    out = pre + w + [K.NOP] * (2 + gap % len(halt)) + halt * (gap // len(halt))
    for k in range(1, 13):
        out += K.store(k, 0x700)[2:] + halt
    return out + halt * 8


def rows():
    out = [("s%s_%d%s" % (q, p, s), read(W[q], p), s) for q in READS for p in (0, 1) for s in ST]
    out += [("t%s_%d_%s" % (q, n, s), read(W[q] * n, 0), s) for q in READS for n in (2, 3) for s in ("pat", "one", "alt")]
    for q in ("09da1bb084004000", "09d91bb0820203a6", "05d91bb084004000"):
        for x, y in PAIRS:
            seed = K.asm("ldi s1, #%d" % x, "ldi s2, #%d" % x, "ldi s3, #%d" % y) + [K.NOP] * 2
            out.append(("a%s_%d%d" % (q, x, y), ENABLE + mk463.kit(seed + W[q], False, 0), "pat"))
    return out + [("l%s_%d" % (q, f), landing(W[q], f), "pat") for q in ("cd41a8d0800203b4", "09d91bb0820203a6") for f in range(6)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, stream) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(ST[stream])
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out573"))
