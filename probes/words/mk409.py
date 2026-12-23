"""Four-hundred-and-ninth round: which R 04000019 00058c00 ..'s p6 tests, and how.

Kit 408: of kit 405's presets only R decides EC8's p6: R_k = 0 (and 0x100) -> p6 0, gen.py's
R_k = 0x3000 + k -> 1.  Here 405's setup (Y / X patterns, e_k = A_k = 0x100k, p all 1) with:
  one_J     R_k = 0 but R_J = 0x3000 (J = 1 .. 15): which R.
  uni_V     every R_k = V (0x1000, 0x3000, 0x8000, 0xFFFF): a threshold on one R, or a compare.
  dist      R_k = 0x100k (distinct, small).
census.py's _a frame.  Read 292 bytes.  Wipe first.

    python3 -I mk409.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

W0400001900058C00 = [0x04000019, 0x00058C00, 0x00000008, 0x29D20000]


def kit(rv):
    pre = []
    for k in range(16):
        pre += K.asm("ldi s2, #%d" % (0x500 + 0x10 * k)) + [K.NOP] + K.store(2, 0x100 * k) + [K.NOP]
        pre += K.asm("lda A1, #%#x" % (0x100 * k), "ldi s2, #%d" % (0x700 + 0x10 * k)) + [K.NOP]
        pre += K.asm("stx A1, s2") + [K.NOP]
    setup = ["lde e%d, #%#x" % (k, 0x100 * k) for k in range(1, 16)]
    setup += ["lda A%d, #%#x" % (k, 0x100 * k) for k in range(1, 16)]
    setup += ["rimm R%d, #%#x" % (k, rv(k)) for k in range(1, 16)]
    w = pre + C.seeds(False) + K.asm(*setup, *K.p_all(1)) + [K.NOP] + W0400001900058C00 + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("one_%d" % j, kit(lambda k, j=j: 0x3000 if k == j else 0)) for j in range(1, 16)]
    rows += [("uni_%x" % v, kit(lambda k, v=v: v)) for v in (0x1000, 0x3000, 0x8000, 0xFFFF)]
    rows.append(("dist", kit(lambda k: 0x100 * k)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out409"))
