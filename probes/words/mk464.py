"""Four-hundred-and-sixty-fourth round: 094118d7 4002a001 ..'s s2 <- 0, a clear or a load?

Kit 463: 094118d7 4002a001 .. writes s8 <- X:[A2] (before the step), A2 <- A2 - 1 and s2 <- 0 under both seed
frames, with Y planted at the e seeds and X at the A seeds.  Kit 463's 1c8f_A_0 frame plus:
  yar    Y:[A_k seed] = 0x0F00 + k and Y:[R_k seed] = 0x0B00 + k
  xnb    X:[A2 - 1] = 0x0C0C0C, X:[A2 + 1] = 0x0D0D0D (A2's neighbours)
  both   yar and xnb
Read 292 bytes.  Wipe first.

    python3 -I mk464.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import census as C  # noqa: E402
import mk459  # noqa: E402
import mk461  # noqa: E402
import mk463  # noqa: E402


def yplants():
    w = []
    for k in range(1, 16):
        for a, v in ((0x200 + 0x10 * k, 0x0F00 + k), (0x3000 + k, 0x0B00 + k)):
            w += K.asm(*K.load24(9, v)) + K.store(9, a) + [K.NOP]
    return w


XNB = [(0x21F, 0x0C0C0C), (0x221, 0x0D0D0D)]


def kit(yar, xnb):
    w = mk463.xplants(False) + (mk459.plant(XNB) if xnb else []) + mk461.plant(False) + (yplants() if yar else [])
    w += C.seeds(False) + K.asm(*K.p_all(0)) + [K.NOP] + mk463.C8F + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("yar", kit(True, False)), ("xnb", kit(False, True)), ("both", kit(True, True))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out464"))
