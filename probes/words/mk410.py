"""Four-hundred-and-tenth round: 04000019 00058c00 ..'s p6 compare on R2.

Kit 409: p6 tests R2 alone, signed (0x8000 / 0xFFFF -> 0), with 0x200 -> 0 and 0x1000 -> 1 at
e4 = 0x400.  Not R2 > R12 (kit 404 B: R2 0x1122, R12 0x176C -> 1).  e4 (0x880 there) or a
constant.  Here 405's setup (R_k = 0) with R2 = V and e4 = E:
  eE_V     E = 0x400, 0x800; V = 0x3FF, 0x400, 0x401, 0x7FF, 0x800, 0x801.
census.py's _a frame.  Read 292 bytes.  Wipe first.

    python3 -I mk410.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

W0400001900058C00 = [0x04000019, 0x00058C00, 0x00000008, 0x29D20000]


def kit(e4, r2):
    pre = []
    for k in range(16):
        pre += K.asm("ldi s2, #%d" % (0x500 + 0x10 * k)) + [K.NOP] + K.store(2, 0x100 * k) + [K.NOP]
        pre += K.asm("lda A1, #%#x" % (0x100 * k), "ldi s2, #%d" % (0x700 + 0x10 * k)) + [K.NOP]
        pre += K.asm("stx A1, s2") + [K.NOP]
    setup = ["lde e%d, #%#x" % (k, 0x100 * k) for k in range(1, 16) if k != 4] + ["lde e4, #%#x" % e4]
    setup += ["lda A%d, #%#x" % (k, 0x100 * k) for k in range(1, 16)]
    setup += ["rimm R%d, #%#x" % (k, r2 if k == 2 else 0) for k in range(1, 16)]
    w = pre + C.seeds(False) + K.asm(*setup, *K.p_all(1)) + [K.NOP] + W0400001900058C00 + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for e4 in (0x400, 0x800):
            for v in (0x3FF, 0x400, 0x401, 0x7FF, 0x800, 0x801):
                i += 1
                name = "e%x_%x" % (e4, v)
                K.write(out, name, kit(e4, v))
                f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out410"))
