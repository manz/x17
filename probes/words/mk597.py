"""Five-hundred-and-ninety-seventh round: the band scale and its block shift.

  s<qqqq>_<v>: 00000380 ccc80000 .. in a layout where its jump (-0xCCE) lands on the way to the dump; frame A, B, or
    s3 = v.  c_<v>: 00000380 ccc80000 .. with 0d118063 00000000 .. and 4f0281d5 a1600301 in its slots, then 22e18137 224aa500 .., s3 = v: a band's exponent.
  h<s6>_<n>: 1d0330e3 00000018 .., s7 = S7[n], p4 clear: is s6 a select or a shift of s7?
  p<n>: 00c00019 66041006 .. then 00000122 00000108 .., A12 = A8 = 0x240: s7 reads what 00c00019 66041006 .. stored.  s6 = S7[n], e8, R6 as seeded.
  q<s6>_<n>: 00e00018 08428004 .. with s6, s7 = S7[n].  r<n>: 1d0330e3 00000018 .., 00c00019 66041006 .., 00e00018 08428004 .., 00c00019 66041006 .., the program's state.
  m<v>: 078001c3 00000050 .., 00000162 0000a0b8 .., 05380179 00000180 .., 000001c2 00000038 .. with s1 = v: the absolute value and the sign.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk597.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk175 import jmp17  # noqa: E402
from mk258 import W1D0330E300000018  # noqa: E402
from mk269 import W00C0001966041006, W00E0001808428004  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk574 import DELAY  # noqa: E402
from mk586 import WORDS as WORDS586  # noqa: E402
from mk587 import WORDS as WORDS587  # noqa: E402

W = dict(WORDS586 + WORDS587)
W0000012200000108 = [0x00000122, 0x00000108, 0x40000000, 0x08300000, 0x18182838, 0x80004A0C]
NOP2 = [K.NOP] * 2
BACK, LAND = 0xCCE, 0x10
S7 = (0x2929DC, 0xF9A680, 0x5175, 0x000123)
S3 = (0xFFFFE6, 0xFFFFE8, 0xFFFFE5, 0xFFFFE7, 7)


def s(k, v):
    return K.asm(*K.load24(k, v)) + NOP2


def far(pre, tail, after):
    w = pre + jmp17(LAND + BACK)
    w += [K.NOP] * (len(pre) + LAND - len(w))
    end = len(pre) + LAND + BACK + 0x10
    w += after + jmp17(end - len(w) - len(after))
    w += [K.NOP] * (len(pre) + LAND + BACK - len(w)) + W["00000380ccc80000"] + tail
    return w + [K.NOP] * (end - len(w))


def kit(w, shift=False, p=0):
    return ENABLE + DELAY + mk463.kit(w, shift, p)


def rows():
    out = [("s00000380ccc80000_A", kit(far([], NOP2, []))), ("s00000380ccc80000_B", kit(far([], NOP2, []), True))]
    out += [("s00000380ccc80000_%d" % i, kit(far(s(3, v), NOP2, []))) for i, v in enumerate(S3)]
    out += [("c_%d" % i, kit(far(s(3, v), W["0d1180630000000001400000000014052e4a0000"] + W["4f0281d5a1600301"], W["22e18137224aa500"]))) for i, v in enumerate(S3)]
    out += [("h%x_%d" % (v, n), kit(s(7, x) + s(6, v) + W1D0330E300000018)) for n, x in enumerate(S7) for v in (0, 1, 3, 5, 0xA, 0xB)]
    at = K.asm("lda A12, #0x240", "lda A8, #0x240") + NOP2
    out += [("p%d" % n, kit(at + s(6, x) + W00C0001966041006 + NOP2 + W0000012200000108)) for n, x in enumerate(S7)]
    out += [("q%x_%d" % (v, n), kit(s(7, x) + s(6, v) + W00E0001808428004)) for n, x in enumerate(S7[:2]) for v in (0, 3, 5)]
    st = K.asm("lde e3, #0xd", "rimm R6, #0xfff6", "lda A12, #0x240", "lda A8, #0x250") + NOP2
    out += [("r%d" % n, kit(st + s(7, x) + s(6, v) + W1D0330E300000018 + W00C0001966041006 + W00E0001808428004 + W00C0001966041006)) for n, (x, v) in
            enumerate(((S7[0], 3), (S7[1], 3), (S7[0], 5), (S7[1], 5)))]
    return out + [("m%s_%d" % (q, i), kit(s(1, v) + W[q])) for q in ("aea", "000001620000a0b8", "0538017900000180", "aca")
                  for i, v in enumerate((0xFFFFFD, 3, 0))]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as st:
                st.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out597"))
