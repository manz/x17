"""Five-hundred-and-ninety-sixth round: where twelve AAC words jump, on which p, and what they write then.

  l<qqqq>_<p>: kit 594's ladder around the word (p all 0, all 1, p<k> = bit b of k).  Read 20 bytes.
  t<qqqq>_<p>: the word, then 0x70 nops, so a forward jump lands before the dump.  Read 292 bytes.
  a58_<k>: only A<k> set, 0x2000.  x977_<r>: s4 = 2 and only <r> set, 0x100.
  c8e4_<r>: only <r> set, 5: which register counts 0x8E4's bits.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk596.py [OUTDIR]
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
from mk574 import DELAY  # noqa: E402
from mk587 import W as W587  # noqa: E402
from mk593 import WORDS as WORDS593  # noqa: E402
from mk594 import PS, ladder  # noqa: E402

NOP2 = [K.NOP] * 2
W = {**W587, **dict(WORDS593)}
W["c51"] = [0x80025416, 0x01180019, 0x80004000]
W["95d"] = [0x00000017, 0x520B0160, 0x41FF6C00]
W["184c"] = [0x19538016, 0x0000050B, 0x6001A000]
W["87a"] = [0x00000017, 0x76000120, 0x40018467]
W["8e4"] = [0x28000457, 0x28D10380, 0x01561073]
LADDER = ("87a", "95d", "184c", "9fb", "a32", "a8b", "17cf", "17d7", "17d9", "17de", "17e3", "c51")
FORWARD = ("87a", "184c", "9fb", "a32", "a8b", "c51")


def p_set(p, ps):
    return K.asm(*K.p_all(p), *["x18.pset p%d" % k for k in ps]) + NOP2


def only(lines, w):
    return ENABLE + DELAY + mk463.kit(mk544.zero("seRA") + K.asm(*lines) + NOP2 + w, False, 0)


def rows():
    out = [("l%s_%s" % (q, n), ladder(W[q], p, ps), 20) for q in LADDER for n, p, ps in PS]
    out += [("t%s_%s" % (q, n), ENABLE + DELAY + mk463.kit(p_set(p, ps) + W[q] + [K.NOP] * 0x70, False, p), 292)
            for q in FORWARD for n, p, ps in PS]
    out += [("a58_%d" % k, only(["lda A%d, #0x2000" % k], W["a58"]), 292) for k in (3, 4, 5, 6)]
    out += [("x977_" + r, only(["ldi s4, #2", line], W["977"]), 292) for r, line in
            (("s2", "ldi s2, #0x100"), ("e2", "lde e2, #0x100"), ("R7", "rimm R7, #0x100"))]
    return out + [("c8e4_" + r, only([line], W["8e4"]), 292) for r, line in
                  (("R5", "rimm R5, #5"), ("s9", "ldi s9, #5"), ("s4", "ldi s4, #5"), ("none", "ldi s15, #0"))]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, n) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PAT)
            f.write("%d %s one %d\n" % (i, name, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out596"))
