"""Six-hundred-and-fifth round: what 100031c1 4e54058a .. tests to set p9, what 2c000019 00060614 .. tests to clear p3.

Kit 563's 100031c1 4e54058a .. set p9 from p all clear with a nonzero word at Y:[e4]; kit 603's 2c000019 00060614 .. cleared p3 in
both seed frames, where the route (ck154) keeps it set.
  d<v>: 100031c1 4e54058a .. in kit 563's route state, p1 and p9 clear, Y:[0x12A6] v.
  k_base: 2c000019 00060614 .. in the route's state, p3 set.  k_<reg>: with one register 0x300C.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk605.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk563  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk191 import half  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk550 import lda  # noqa: E402

W5D9 = dict(mk563.WORDS)["100031c14e54058a"]
W2C00001900060614 = [0x2C000019, 0x00060614, 0x0858A000, 0x21F20000]
STATE = {
    "e": {1: 0x2ED7, 9: 0x3FD, 10: 0x2E6F, 12: 0x3FF, 13: 0x11F, 14: 0xFFFF, 15: 0x13CE},
    "R": {1: 0x880, 2: 0x60, 3: 0x31, 6: 1, 7: 0x38, 8: 0x30, 9: 3, 11: 1, 12: 1, 13: 0xC},
    "A": {1: 0x880, 2: 0x4B8, 3: 0x4B7, 4: 1, 5: 0x87F, 6: 0x880, 7: 0xC80, 8: 0x880, 9: 0x1341, 10: 0x31,
          12: 1, 14: 0x31, 15: 1},
}
BIG = 0x300C


def seeded(state, p):
    out = []
    for k in range(1, 16):
        out += K.asm("ldi s%d, #1" % k, "lde e%d, #%#x" % (k, state["e"].get(k, 0)),
                     "rimm R%d, #%#x" % (k, state["R"].get(k, 0)))
        if k != 13:
            out += lda(k, state["A"].get(k, 0))
    return out + K.asm(*["x18.pset p%d" % k for k in p]) + [K.NOP] * 2


def test_5d9(value):
    keep = mk563.P, mk563.Y
    mk563.P, mk563.Y = tuple(k for k in keep[0] if k != 9), {**keep[1], 0x12A6: value}
    try:
        return ENABLE + mk463.kit(mk563.route(0) + [K.NOP] * 2 + W5D9, False, 0)
    finally:
        mk563.P, mk563.Y = keep


def test_58c(reg=None):
    state = {f: dict(v) for f, v in STATE.items()}
    if reg:
        state[reg[0]][int(reg[1:])] = BIG
    return ENABLE + mk463.kit(half(BIG, 0) + seeded(state, (3, 6, 8)) + W2C00001900060614, False, 0)


def rows():
    out = [("d%x" % v, test_5d9(v)) for v in (0, 1, 2, 3, 0x7FFF, 0x8000, 0xFFFF)]
    regs = ["%s%d" % (f, k) for f in "eRA" for k in range(1, 16) if (f, k) != ("A", 13)]
    return out + [("k_base", test_58c())] + [("k_" + r, test_58c(r)) for r in regs]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out605"))
