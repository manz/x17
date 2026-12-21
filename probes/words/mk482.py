"""Four-hundred-and-eighty-second round: jumps inside an END's shadow, and 0x1479's p7 source.

Kit 481: 0x1479 sets p7 whatever Y:[e5] holds.  On the route silicon still falls through 0x1487
(its p7 jump, -14) inside 0x146E's END shadow.  Either jumps do not fire in a shadow, or p7
comes from elsewhere.
  sh_p7 / sh_np: s14 <- 0x5A5A, p7 set / clear, 0x146E's END, 2 marker pairs, 0x1487, then
          kit 477's sled.  No jump: 8 cells either way.  If 0x1487 jumps on p7 in the shadow,
          -14 lands on the nop before the END and sh_p7 writes fewer / repeated cells.
  e3_<v>: 0x1479 alone in kit 463's A frame, p all 0, with e3 <- v after the seeds (0x1479 does
          e3 -= 1): v = 1, 0, 0x8001, 0x8000.  p7 per row: an e3 count would give 0 / 0 or 1 /
          ... (e3_new > 0 as 915's counted jr).
  e5_<v>: likewise with e5 <- v (e5 += 1): v = 0xFFFF, 0x7FFF, 0.
Read 292 bytes.  Wipe first.

    python3 -I mk482.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import census as C  # noqa: E402
import mk461  # noqa: E402
import mk463  # noqa: E402
import mk477  # noqa: E402
import mk478  # noqa: E402
import mk481  # noqa: E402

W1487 = mk478.WORDS[0][1]


def shadow(p7):
    w = K.asm("ldi s14, #0x5a5a", "x18.pset p7" if p7 else "x18.pclr p7") + [K.NOP] + mk477.ENDS[0][1]
    cell = 0
    for j in range(140):
        if j == 2:
            w += W1487
        w += K.asm("lde e1, #%#x" % (mk477.CELL + cell)) + mk477.STORE
        cell += 1
    return w


def counter(reg, v):
    w = mk463.xplants(False) + mk461.plant(False) + C.seeds(False) + K.asm(*K.p_all(0))
    w += K.asm("lde %s, #%#x" % (reg, v)) + [K.NOP] + mk481.W1479 + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("sh_p7", shadow(True)), ("sh_np", shadow(False))]
    rows += [("e3_%04x" % v, counter("e3", v)) for v in (1, 0, 0x8001, 0x8000)]
    rows += [("e5_%04x" % v, counter("e5", v)) for v in (0xFFFF, 0x7FFF, 0)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out482"))
