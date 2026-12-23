"""Four-hundred-and-eighth round: which part of kit 405's setup clears 04000019 00058c00 ..'s p6.

Kit 405 (EC8 alone, p all 1) cleared p6; kits 404 / 406 / 407 did not, R12 / Y:[e4] and X words
included (e4 = 0x400 in 405 too: e_k = 0x100k).  Here 405's setup with one group left out per
row: Y:[0x100k] = 0x500 + 0x10k, X:[0x100k] = 0x700 + 0x10k, e_k = 0x100k, A_k = 0x100k,
R_k = 0 (k 1..15), p all 1.  census.py's _a frame.
  full       405's setup (control: p6 0).
  no_G       without group G (y, x, e: e4 kept 0x400, a, r: gen.py R seeds).
  e4_V       405's setup with e4 = V (0x1000, 0xFFF, 0x7FFF, 0xFFFF).
Read 292 bytes.  Wipe first.

    python3 -I mk408.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

W0400001900058C00 = [0x04000019, 0x00058C00, 0x00000008, 0x29D20000]
ALL = ("y", "x", "e", "a", "r")


def kit(groups, e4=0x400):
    pre = []
    for k in range(16):
        if "y" in groups or k == 4:
            pre += K.asm("ldi s2, #%d" % (0x500 + 0x10 * k)) + [K.NOP] + K.store(2, 0x100 * k) + [K.NOP]
        if "x" in groups:
            pre += K.asm("lda A1, #%#x" % (0x100 * k), "ldi s2, #%d" % (0x700 + 0x10 * k)) + [K.NOP]
            pre += K.asm("stx A1, s2") + [K.NOP]
    setup = ["lde e%d, #%#x" % (k, 0x100 * k) for k in range(1, 16) if "e" in groups and k != 4]
    setup += ["lde e4, #%#x" % e4]
    setup += ["lda A%d, #%#x" % (k, 0x100 * k) for k in range(1, 16) if "a" in groups]
    setup += ["rimm R%d, #0" % k for k in range(1, 16) if "r" in groups]
    w = pre + C.seeds(False) + K.asm(*setup, *K.p_all(1)) + [K.NOP] + W0400001900058C00 + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("full", kit(ALL))]
    rows += [("no_" + g, kit(tuple(x for x in ALL if x != g))) for g in ALL]
    rows += [("e4_%x" % v, kit(ALL, v)) for v in (0x1000, 0xFFF, 0x7FFF, 0xFFFF)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out408"))
