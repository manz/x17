"""Four-hundred-and-seventy-fourth round: 00000003 00000000 ..'s p7 and 00021fd6 07000006 ..'s jump.

ck75: silicon is clean at 0a00000c but never reaches 80000018 20000003 .., where x17 goes after 00021fd6 07000006 ..'s jump
(x17 sets p7 <- 1 at 00000003 00000000 .., 1584's condition OPEN, then jumps at 00021fd6 07000006 ..).  Rows:
  144a_S_P   00000003 00000000 .. alone, kit 463's A / B frames, p all 0 / 1
  144a_u     00000003 00000000 .. alone, kit 471's one-bit seeds, p all 0
  1450_p7X_restY  00021fd6 07000006 .. alone, A frame, p7 = X, every other p = Y
A jump shows as unwritten cells.  Read 292 bytes.  Wipe first.

    python3 -I mk474.py [OUTDIR]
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
import mk471  # noqa: E402

W4A = [0x00000003, 0x00000000, 0x8694E000, 0x0800000C, 0x0004C000, 0x00200120]
W50 = [0x00021FD6, 0x07000006, 0x00010A00]


def kit_p(words, rest, p7):
    w = mk463.xplants(False) + mk461.plant(False) + C.seeds(False)
    w += K.asm(*K.p_all(rest, skip=(7,))) + K.asm("%s p7" % ("x18.pset" if p7 else "x18.pclr"))
    w += [K.NOP] + words + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("144a_%s_%d" % (s, p), mk463.kit(W4A, s == "B", p)) for s in "AB" for p in (0, 1)]
    rows += [("144a_u", mk471.kit(W4A, 1))]
    rows += [("1450_p7%d_rest%d" % (p7, rest), kit_p(W50, rest, p7)) for rest in (0, 1) for p7 in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out474"))
