"""Five-hundred-and-sixty-ninth round: where the unmodelled jumps land.

Kits 565 - 568 have words that leave the kit; none says where to.  Here each word sits between two
sleds of N one-syllable counters.  The kit jumps straight to the word; behind it (and before the
word) the predicates are turned to the state that does not jump, so a backward jump comes through
once.  mk126's stream-on, kit 463's frame A and dump:
  <qqq>_p<k>_<a>: the word with only p<k> set (all: every p, 0: none), a nops first (alignment).
  s5: forward counters run, s6: backward ones.
  forward by d: s5 = N + 2 + len - d (d > len + 2).  Backward by d: s6 = d - 0x3E (the p
  words are 62 syllables), s5 = N + 2.  no jump: s5 = N, s6 = 0.
  a backward jump of 0x3E or less lands in the p words and may never end.
  o<qqq>_<k>: the word alone, only p<k> set; n<qqq>_<k>: every p but p<k>.  Cut: it jumped.
631 (+0x17 on p1) and 64b (-0x54 on p1 clear) are controls.  Read 292 bytes,
.stream files beside.  Wipe first.

    python3 -I mk569.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk565  # noqa: E402
import mk568  # noqa: E402
from mk126 import ENABLE  # noqa: E402

N = 0x180
W = dict(mk565.WORDS + mk568.WORDS)
ALL = range(1, 16)
CASES = [("45e0014b", (1,), 0), ("0400b808", (1,), 0), ("445ff58b", (), 1), ("00000017320601a0", (1,), 0), ("00000017320601a0", (), 0), ("6a000019000a0215", (), 0), ("6a000019000a0215", ALL, 0),
         ("00000017520b0160", ALL, 0), ("cd41a8d0800203b4", ALL, 0), ("09d91bb0820203a6", ALL, 0), ("0000001690000008", ALL, 0), ("0080041084044000", (), 1), ("0080041082024000", (), 1), ("5461cc8b", ALL, 0)]


def sled(word, ps, after, pad):
    front = ["ldi s5, #0", "ldi s6, #0", "ldi s14, #1"] + K.p_all(0) + ["x18.pset p%d" % k for k in ps]
    front += ["alu s0, s0, s0, #0"] * (2 + pad) + ["jmp #1, #0, go"] + ["alu s0, s0, s0, #0"] * 2 + ["alu s6, s6, s14, #14"] * N
    front += K.p_all(after) + ["alu s0, s0, s0, #0"] * 2 + ["go: alu s0, s0, s0, #0"]
    return K.asm(*front)[:-1] + word + K.asm(*["alu s5, s5, s14, #14"] * N)


def rows():
    out = []
    for q, ps, after in CASES:
        tag = "all" if len(ps) == 15 else str(ps[0]) if ps else "0"
        out += [("%s_p%s_%d" % (q, tag, a), ENABLE + mk463.kit(sled(W[q], ps, after, a), False, 0)) for a in (0, 3)]
    def one(ps, w):
        return ENABLE + mk463.kit(K.asm(*["x18.pset p%d" % k for k in ps]) + [K.NOP] * 2 + w, False, 0)

    out += [("o%s_%d" % (q, k), one([k], W[q])) for q in ("00000017520b0160", "cd41a8d0800203b4", "09d91bb0820203a6", "0000001690000008") for k in ALL]
    return out + [("n%s_%d" % (q, k), one([j for j in ALL if j != k], W[q])) for q in ("0080041084044000", "0080041082024000") for k in ALL]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(b"\xa5" * 256)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out569"))
