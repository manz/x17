"""Five-hundred-and-sixty-second round: 0005db36 01080001 .., 00000000 00000000 ..'s p1, 42000019 00060614 ..'s p3.

0005db36 01080001 81de5200 is the first word packet 3 reaches that x17 cannot run.
00000000 00000000 00004000 00000005 00000020 80000010 00000000 returns under a call and
cleared p1 (938); ck137 has p1 set after it in packet 3.  42000019 00060614 ..'s p3 is 1 with every A zero (kit
561).  mk126's stream-on (A5 repeated), then kit 463's frame and dump:
  18f1_<f>_<p>, 18f1_z<g>: frame f / the g seeds all 0.
  1fbb_y<V>: a jmp mode 4 call to it over Y:0x1010 (frame A's Y:[e1]) = V, p all 1; 1fbb_z<g>.
  54f_A<k>: A<k> alone 0, p all 1;  54f_n<k>: every A but A<k> 0.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk562.py [OUTDIR]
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
from mk550 import lda  # noqa: E402

W18 = [0x0005DB36, 0x01080001, 0x81DE5200]
W1F = [0x00000000, 0x00000000, 0x00004000, 0x00000005, 0x00000020, 0x80000010, 0x00000000]
W54 = [0x42000019, 0x00060614, 0x0A6A2000, 0x21D60000]


def frame(words, shift=False, p=0):
    return ENABLE + mk463.kit(words, shift, p)


def called(pre):
    """pre, a mode 4 call to W1F past the frame's halts, and the dump at the return."""
    build = lambda at: ENABLE + mk463.kit(pre + [K.NOP] * 2 + [0x4080000B | at << 5, K.NOP, K.NOP], False, 1)  # noqa: E731
    n = len(build(0))
    return build(n + 8) + [K.NOP] * 8 + W1F + [K.NOP] * 2 + K.asm("x17.halt") * 8


def cell(v):
    return K.asm(*K.load24(9, v)) + K.store(9, 0x1010) + K.asm("ldi s9, #0x923")


def rows():
    out = [("0005db3601080001_%s_%d" % (f, p), frame(W18, f == "B", p)) for f in "AB" for p in (0, 1)]
    out += [("0005db3601080001_z%s" % g, frame(mk544.zero(g) + W18)) for g in ("s", "e", "R", "A", "seRA")]
    out += [("000000000000000000004000_y%x" % v, called(cell(v))) for v in (0, 1, 0x0A00, 0x8001)]
    out += [("000000000000000000004000_z%s" % g, called(mk544.zero(g))) for g in ("s", "e", "R", "A")]
    out += [("4200001900060614_A%d" % k, frame(lda(k, 0) + [K.NOP] * 2 + W54, False, 1)) for k in range(1, 16)]
    zero = lambda n: [w for k in range(1, 16) if k != n for w in lda(k, 0)]  # noqa: E731
    return out + [("4200001900060614_n%d" % k, frame(zero(k) + [K.NOP] * 2 + W54, False, 1)) for k in range(1, 16)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(b"\xa5" * 256)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out562"))
