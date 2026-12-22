"""Five-hundred-and-seventy-seventh round: what kit 575 leaves open in AAC's Huffman handlers.

Frame A, mk574's wait for the stream, then kit 463's dump unless said:
  b<q>_<S>[g]: 0x17EF, 0x17FF, 0x181B, 0x182B, 0x1896 over a stream of all S (00, ff, a5), p all 0; g
    adds mk312's getb8 probe into A15.
  c<q>_<i>: 0x180D (s4 against s2) and 0x1839 (s10 against s4), the pair set to PAIRS[i].
  a<q>_<t>: 0x1813 and 0x183F, where A10 comes from: z<g> a register group zero, s<V> s15 = V, x
    A10 = 0x230 (X planted), n<k> s_k alone zero.
  l<q>_<t>: 0x1852, 0x187A, 0x1885, where s1 / s2 is loaded from: z<g>, and y: e15 = 0xE006, so that
    R10 + e15 is 0x1010, a planted cell.
  n1865_p<k>, l18b7_p<k>: only p<k> set.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk577.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk544  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk574 import DELAY, row  # noqa: E402
from mk575 import WORDS  # noqa: E402

W = dict(WORDS)
PAIRS = [(5, 9), (9, 9), (9, 5), (0, 5), (5, 0), (0, 0), (-3, 2), (2, -3), (-3, -3), (16, 15), (15, 16)]


def kit(words, p=0):
    return ENABLE + DELAY + mk463.kit(list(words) + [K.NOP], False, p)


def only(k):
    return K.asm("x18.pset p%d" % k) + [K.NOP] * 2


def setup(*lines):
    return K.asm(*lines) + [K.NOP] * 2


def rows():
    out = []
    for q in ("17ef", "17ff", "181b", "182b", "1896"):
        for s in (0x00, 0xFF, 0xA5):
            out += [("b%s_%02x" % (q, s), kit(W[q]), bytes([s]) * 256), ("b%s_%02xg" % (q, s), row(W[q]), bytes([s]) * 256)]
    for q, a, b in (("180d", 4, 2), ("1839", 10, 4)):
        for i, (x, y) in enumerate(PAIRS):
            out.append(("c%s_%d" % (q, i), kit(setup("ldi s%d, #%d" % (a, x), "ldi s%d, #%d" % (b, y)) + W[q]), PAT))
    for q in ("1813", "183f"):
        out += [("a%s_z%s" % (q, g), kit(mk544.zero(g) + W[q]), PAT) for g in "seRA"]
        out += [("a%s_s%x" % (q, v), kit(setup("ldi s15, #%d" % v) + W[q]), PAT) for v in (1, 0x100)]
        out += [("a%s_x" % q, kit(setup("lda A10, #0x230") + W[q]), PAT)]
        out += [("a%s_n%d" % (q, k), kit(setup("ldi s%d, #0" % k) + W[q]), PAT) for k in range(1, 16)]
    for q in ("1852", "187a", "1885"):
        out += [("l%s_z%s" % (q, g), kit(mk544.zero(g) + W[q]), PAT) for g in "seRA"]
        out += [("l%s_y" % q, kit(setup("lde e15, #0xE006") + W[q]), PAT)]
    out += [("n1865_p%d" % k, kit(only(k) + W["1865"]), PAT) for k in range(1, 16)]
    return out + [("l18b7_p%d" % k, kit(only(k) + W["18b7"]), PAT) for k in range(1, 16)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, stream) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(stream)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out577"))
