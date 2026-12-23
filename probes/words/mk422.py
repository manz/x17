"""Four-hundred-and-twenty-second round: 08856819 00004502 ..'s s7 and p7.

Kit 421: from the route's registers 08856819 00004502 .. leaves s7 = 0 and sets p7; from seeds (kits 404, 419,
420) s7 = 0x421C (A) / 40000005 (B) and p7 = 0.  Guess: p7 <- (s7 == 0), s7 a product with an X
cell (x17 reads X:[0] on the route; the seed kits' cells were stale).  census.py's _a frame:
  r_V        kit 421's route frame, X:[0] = V (0x123 / 0x2000)
  r_V_s      the same with s2 .. s5 = 5, 7, 9, 0xB
  az         seeds A, p all 0, X:[e_k] = X:[R_k] = X:[A_k] = X:[0] = 0
  ez         seeds A, p all 0, X:[e_k] = 0 only
Read 292 bytes.  Wipe first.

    python3 -I mk422.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
import mk421  # noqa: E402


def xset(cells):
    w = []
    for addr, v in cells:
        w += K.asm("lda A1, #%#x" % addr, "ldi s2, #%#x" % v) + [K.NOP] + K.asm("stx A1, s2") + [K.NOP]
    return w


def tail():
    body, _ = C.dump_a()
    return mk421.W0885681900004502 + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def route(v, s=False):
    w = mk421.frame(1, 0)
    if s:
        w += K.asm(*["ldi s%d, #%#x" % (k, 2 * k + 1) for k in (2, 3, 4, 5)]) + [K.NOP]
    lda = K.asm("lda A1, #0", "ldi s13, #%#x" % v) + [K.NOP] + K.asm("stx A1, s13") + [K.NOP]
    # restore A1 and s13 to the frame's values after the store
    return w + lda + K.asm("lda A1, #0x400", "ldi s13, #0") + [K.NOP] + tail()


def seeded(cells):
    return xset(cells) + C.seeds(False) + K.asm(*K.p_all(0)) + [K.NOP] + tail()


def main(out):
    os.makedirs(out, exist_ok=True)
    e = [0x1000 + 0x10 * k for k in range(1, 16)]
    r = [0x3000 + k for k in range(1, 16)]
    a = [0x200 + 0x10 * k for k in range(1, 16)]
    rows = [("r_%x" % v, route(v)) for v in (0x123, 0x2000)]
    rows += [("r_%x_s" % v, route(v, True)) for v in (0x123, 0x2000)]
    rows += [("az", seeded([(c, 0) for c in e + r + a + [0]])), ("ez", seeded([(c, 0) for c in e]))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out422"))
