"""Five-hundred-and-seventy-second round: the stream bits the group loop reads, and its jumps' landings.

The loop at 1c000016 14050400 .. reads as section data: a 4-bit codebook, then a 5-bit length that repeats while it
is 31.  x17 reads zeros there.  mk126's stream-on:
  r<nn>_<s>: silicon's registers at 1c000016 14050400 .. (kit 565), the first nn words from there, stream s, then
  mk312's getb8 probe into A15 and kit 463's dump.  Streams: pat 12 34 56 78 9A BC DE F0; ff; esc
  0000 11111 10010 (book 0, 31 + 18), then 1s; one 0000 00001, then 1s.
  l<qqq>_p<k>_<f>: frame A, only p<k> set (0: none), e1 at Y:0x700, the word, two nops, then from
  q + len + 2 + f a store of s1 and a halt, a store of s2 and a halt, .. s12: five syllables each.
  Cell 0 names the block it landed on (0x?23, the register number first).  626 is the control: + 0xA.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk572.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT, PROBE  # noqa: E402
from mk565 import WORDS, route  # noqa: E402
from mk569 import W  # noqa: E402

STREAMS = {"pat": PAT, "ff": b"\xff" * 256, "esc": b"\x0f\xcb" + b"\xff" * 254, "one": b"\x00\xff" + b"\xff" * 254}
JUMPS = [("45e0014b", 1), ("00000017320601a0", 1), ("00000017320601a0", 0), ("6a000019000a0215", 0), ("00000017520b0160", 2), ("0000001690000008", 1), ("0080041082024000", 0), ("0080041084044000", 0), ("cd41a8d0800203b4", 1), ("09d91bb0820203a6", 1)]


def landing(q, p, f):
    w = K.seeds() + K.asm(*K.p_all(0), *(["x18.pset p%d" % p] if p else [])) + [K.NOP] * 2 + [0x44000006 | 0x700 << 5] + [K.NOP] * 2 + W[q] + [K.NOP] * (2 + f)
    halt = K.asm("x17.halt")
    for k in range(1, 13):
        w += K.store(k, 0x700)[2:] + halt
    return w + halt * 0x100


def rows():
    out = [("r%02d_%s" % (n, s), ENABLE + mk463.kit(route() + [x for _, w in WORDS[:n] for x in w] + [K.NOP] * 3 + PROBE, False, 0), s)
           for s in STREAMS for n in range(7)]
    return out + [("l%s_p%d_%d" % (q, p, f), landing(q, p, f), "pat") for q, p in JUMPS for f in range(5)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, stream) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(STREAMS[stream])
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out572"))
