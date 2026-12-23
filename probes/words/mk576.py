"""Five-hundred-and-seventy-sixth round: when does 00000000 00000000 .. clear p1?

ck142: in packet 0 (6 bytes) silicon has p1 0 after 00000000 00000000 .., in packet 3 (75 bytes) it keeps it.  Kits
562 and 563 called it before their stream was there (574), and disagree.  Here a mode 4 call to it
after mk574's wait, p all 1, frame A:
  n<bytes>: a stream of that many bytes, nothing read (0: the stream on, no file).
  r<bits>_<bytes>: that many bits read first, one 0x00800410 82024000 (p1 clear) a bit, then p1 set.
  y<V>: 64 bytes, lde e1, #0x1010 the last word before 00000000 00000000 .., Y:0x1010 = V.
  z<g>: 64 bytes, group g zero; off: the stream not enabled.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk576.py [OUTDIR]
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
from mk562 import W1F, cell  # noqa: E402
from mk574 import DELAY  # noqa: E402

BIT, NOP2 = [0x00800410, 0x82024000], [K.NOP] * 2
LDE1 = [0x44000006 | 0x1010 << 5]


def called(pre, last=(), enable=ENABLE):
    """pre, a mode 4 call to last + W1F past the frame's halts, and the dump at the return."""
    def build(at):
        return enable + DELAY + mk463.kit(pre + NOP2 + [0x4080000B | at << 5] + NOP2, False, 1)

    n = len(build(0))
    return build(n + 8) + [K.NOP] * 8 + list(last) + W1F + NOP2 + K.asm("x17.halt") * 8


def read(bits):
    one = K.asm("x18.pclr p1") + NOP2 + BIT + NOP2
    return one * bits + K.asm("x18.pset p1")


def rows():
    out = [("n%d" % n, called([]), n) for n in (0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 12, 16, 17, 32, 64, 75, 256)]
    out += [("r%d_%d" % (b, n), called(read(b)), n) for b, n in ((1, 4), (1, 6), (19, 6), (19, 8), (19, 75), (8, 8), (8, 16))]
    out += [("y%x" % v, called(cell(v), LDE1), 64) for v in (0, 1, 0x0A01, 0x8001)]
    out += [("z%s" % g, called(mk544.zero(g)), 64) for g in ("s", "e", "R", "A")]
    return out + [("off", called([], (), []), 0)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, n) in enumerate(rows(), 1):
            K.write(out, name, w)
            if n:
                with open(os.path.join(out, name + ".stream"), "wb") as s:
                    s.write(b"\xa5" * n)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out576"))
