"""Five-hundred-and-sixty-third round: a run of words in packet 3, 88001804 01800518 ..'s e1, 00000000 00000000 ..'s p1.

ck138 agrees at d0156810 4014010a and parts at 00200017 50010003 ..: silicon has e6 1, R2 1, R4 0x31, A10 0x31 where x17 has
0x12A6, 0x12A6, 0 and 0.  p1 is set there on silicon (00000000 00000000 .. kept it).  mk126's stream-on, then kit
463's frame and dump:
  c<n>_<p1>: the route's registers at d0156810 4014010a and its Y words, the first n words of d0156810 4014010a .. 1400000f a0002000.
  w<qqq>_<p>: one of those words alone, frame A.
  e1_<p>: 88001804 01800518 .. with p3 set, then s9 <- e1.
  1fbb_<op>: a mode 4 call to 00000000 00000000 .., p all 1, with op the last thing before the call's nops: i0 / i1
  ldi s5, #0 / 1; r0 rimm R5, #0; l0 lda A5, #0; e0 lde e5, #0; a0 alu s5, s0, s0; i0i1 both.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk563.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk191 import half  # noqa: E402
from mk550 import lda  # noqa: E402
from mk558 import W6  # noqa: E402
from mk562 import called  # noqa: E402

S, E, R, A = ({3: 0x1, 4: 0x4, 5: 0x7e, 6: 0x7e, 8: 0x1, 11: 0x2},
              {2: 0xfffd, 3: 0x2ed1, 4: 0x2a6c, 5: 0x480, 6: 0x12a6, 10: 0x285a, 11: 0x30, 12: 0x3a0, 14: 0xffff},
              {3: 0x1, 5: 0xc00, 6: 0x31, 7: 0x3a0, 8: 0x1451, 9: 0x30, 12: 0x4, 13: 0x110},
              {1: 0x7e, 3: 0x31, 4: 0x1, 5: 0xcff, 6: 0xa7f, 7: 0xf01, 8: 0x1447, 9: 0x1, 10: 0x440, 12: 0x480, 15: 0x1})
P = (3, 5, 6, 8, 9, 10, 11, 12, 13, 14, 15)
Y = {0x10AD: 0, 0x12A6: 1, 0x12A0: 0x31, 0x12A2: 0x32, 0x12A4: 1, 0x129E: 5}
WORDS = [("d01568104014010a", [0xD0156810, 0x4014010A]), ("5ac0028a", [0x5AC0028A]), ("641568104414012a", [0x64156810, 0x4414012A]),
         ("100031c14e54058a", [0x100031C1, 0x4E54058A, 0x00024280, 0x80000003, 0x00000081, 0x00001800, 0x00000000]),
         ("28f6469046860000", [0x28F64690, 0x46860000]), ("1000400400000582", [0x10004004, 0x00000582, 0x00100000, 0x20000000, 0x00000839, 0x32060000]),
         ("1400000fa0002000", [0x1400000F, 0xA0002000])]


def route(p1):
    out = [w for a, v in Y.items() for w in half(a, v)]
    for k in range(1, 16):
        out += K.asm(*K.load24(k, S.get(k, 0)), "lde e%d, #%#x" % (k, E.get(k, 0)), "rimm R%d, #%#x" % (k, R.get(k, 0)))
        if k != 13:
            out += lda(k, A.get(k, 0))
    return out + K.asm(*["x18.pset p%d" % k for k in P + ((1,) if p1 else ())]) + [K.NOP] * 2


def rows():
    out = [("c%d_%d" % (n, p1), ENABLE + mk463.kit(route(p1) + [w for _, x in WORDS[:n] for w in x], False, 0)) for p1 in (1, 0) for n in (7, 6, 5, 4, 3, 2, 1, 0)]
    out += [("w%s_%d" % (q, p), ENABLE + mk463.kit(w, False, p)) for q, w in WORDS for p in (0, 1)]
    out += [("e1_1", ENABLE + mk463.kit(K.asm("x18.pset p3") + [K.NOP] * 2 + W6 + [K.NOP] * 2 + mk476.E1S9, False, 0))]
    ops = {"i0": ["ldi s5, #0"], "i1": ["ldi s5, #1"], "r0": ["rimm R5, #0"], "l0": ["lda A5, #0"], "e0": ["lde e5, #0"],
           "a0": ["alu s5, s0, s0, #14"], "i0i1": ["ldi s5, #0", "ldi s6, #1"], "i1i0": ["ldi s5, #1", "ldi s6, #0"]}
    return out + [("1fbb_%s" % n, called(K.asm(*o))) for n, o in ops.items()]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(b"\xa5" * 256)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out563"))
