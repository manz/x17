"""Four-hundred-and-thirty-second round: where 005001d7 8002a060 ..'s s5 comes from.

Kit 431: 005001d7 8002a060 c0005401 steps neither e4 nor A12, as x17 has it, but writes
s5 (seeds A 0xFFDBC3, B 0x5B45, route 0x936F): x17 reads X:[A12] there, stale in every kit.
005001d7 8002a060 .. alone, census.py's _a frame, gen.py seeds A (A12 = 0x2C0, e4 = 0x1040), p all 0, with
X / Y cells around A12 and e4 holding distinct values:
  m          X:[0x2C0] 0x111, X:[0x2C1] c1000034 3200016a, Y:[0x2C0] 0x333, Y:[0x2C1] 0x444,
             X:[0x1040] 0x555, Y:[0x1040] 0x666, X:[0x103F] 0x777, Y:[0x103F] 0x888
  m500       the same cells, then A12 <- 0x500 with X:[0x500] 0x999, Y:[0x500] 9c05d935 24000506
Read 292 bytes.  Wipe first.

    python3 -I mk432.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
import mk431  # noqa: E402

XS = [(0x2C0, 0x111), (0x2C1, 0x222), (0x1040, 0x555), (0x103F, 0x777)]
YS = [(0x2C0, 0x333), (0x2C1, 0x444), (0x1040, 0x666), (0x103F, 0x888)]


def cells(xs, ys):
    w = []
    for addr, v in xs:
        w += K.asm("lda A1, #%#x" % addr, "ldi s2, #%#x" % v) + [K.NOP] + K.asm("stx A1, s2") + [K.NOP]
    for addr, v in ys:
        w += K.asm("ldi s2, #%#x" % v) + [K.NOP] + K.store(2, addr) + [K.NOP]
    return w


def kit(a12):
    xs, ys = list(XS), list(YS)
    if a12:
        xs.append((a12, 0x999))
        ys.append((a12, 0xAAA))
    w = cells(xs, ys) + C.seeds(False) + K.asm(*K.p_all(0))
    if a12:
        w += K.asm("lda A12, #%#x" % a12)
    body, _ = C.dump_a()
    return w + [K.NOP] + mk431.CB + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("m", kit(0)), ("m500", kit(0x500))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out432"))
