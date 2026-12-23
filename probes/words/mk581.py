"""Five-hundred-and-eighty-first round: what kit 578 leaves open in a run of words.

Frame A, kit 578's shape (the wait for the stream, the word, kit 463's dump):
  j<qqqq>_<b>: p<k> = bit b of k: the four rows spell the p a jump tests.
  z<qqqq>_<g>: group g zero, p clear: what the word's p write compares (g: s, e, R, A, all).
  v<qqqq>_<v>: every e = v, p clear.
  b<qqqq>_<s>: streams a5 a5 .., ff ff .. and 00 00 ..: 00280410 81004000 and c0000416 92404384 .. as stream reads.
  o<r>: 090101d1 41841900 arms the halt deadline, so its row dumps one register (halfwords 0 and 1).
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk581.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import census as C  # noqa: E402
import mk463  # noqa: E402
import mk544  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk574 import DELAY  # noqa: E402
from mk578 import WORDS  # noqa: E402

W = dict(WORDS)
JUMPS = ("18002017a0020592", "1800180401b00528", "200000193fa40088", "00000017760001a0", "1c00001600b0005f", "0176880000580098", "80000017e002810a")
CONDS = ("005001d90002a048", "a3ee60b236780000", "189cd40100000501", "a800800100000583", "000000030002a068", "2800045728d10380", "fffff9c2000001070000600002180000", "00054e1700072200")
OUT = {"s": K.out_s, "e": K.out_e, "R": K.out_r, "A": K.out_a}
REGS = [("s", k) for k in C.S_DUMP] + [("e", k) for k in range(2, 16)] + [(g, k) for g in "RA" for k in range(1, 16)]


def frame(words, pre=()):
    return ENABLE + DELAY + mk463.kit(list(pre) + words, False, 0)


def bits(b):
    return K.asm(*["x18.pset p%d" % k for k in range(1, 16) if k >> b & 1]) + [K.NOP] * 2


def every_e(v):
    return K.asm(*["lde e%d, #%#x" % (k, v) for k in range(1, 16)]) + [K.NOP] * 2


def one(group, k):
    w = mk463.xplants(False) + mk463.mk461.plant(False) + C.seeds(False) + K.asm(*K.p_all(0)) + [K.NOP]
    return ENABLE + DELAY + w + W["090101d141841900"] + [K.NOP] * 3 + OUT[group](k, 0) + K.asm("x17.halt") * 0x200


def rows():
    out = [("j%s_%d" % (q, b), frame(W[q], bits(b)), PAT) for q in JUMPS for b in range(4)]
    out += [("z%s_%s" % (q, n), frame(W[q], mk544.zero(g)), PAT) for q in CONDS
            for n, g in (("s", "s"), ("e", "e"), ("R", "R"), ("A", "A"), ("all", "seRA"))]
    out += [("v%s_%x" % (q, v), frame(W[q], every_e(v)), PAT) for q in CONDS for v in (1, 2, 0x8001)]
    out += [("b%s_%02x" % (q, s), frame(W[q]), bytes([s]) * 256) for q in ("0028041081004000", "c000041692404384") for s in (0xA5, 0xFF, 0)]
    return out + [("o%s%d" % r, one(*r), PAT) for r in REGS]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, stream) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(stream)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out581"))
