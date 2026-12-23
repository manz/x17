"""Four-hundred-and-sixtieth round: where 06600019 08088d00 ..'s s3 comes from.

Kit 459: s3 is not X:[A3] (plants there and a moved A3 change nothing).  B's 0xFFCD24 is
sx16(0xCD24), so s3 may be a sign-extended Y load (head[24:21] = 3 is the usual load dest).
Each file plants Y (K.store via s9) before kit 458's A frame (p all 0), then runs 06600019 08088d00 ..:
  ye     Y:[e_k seed] = 0x0A00 + k, k = 1..15
  yr     Y:[R_k seed] = 0x0B00 + k
  ya     Y:[A_k seed] = 0x0C00 + k
  none   no plants
Read 292 bytes.  Wipe first.

    python3 -I mk460.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import census as C  # noqa: E402
import mk458  # noqa: E402

E_SEED = [0x1000 + 0x10 * k for k in range(1, 16)]
R_SEED = [0x3000 + k for k in range(1, 16)]
A_SEED = [0x200 + 0x10 * k for k in range(1, 16)]


def plant(addrs, base):
    w = []
    for k, a in enumerate(addrs, 1):
        w += K.asm(*K.load24(9, base + k)) + K.store(9, a) + [K.NOP]
    return w


def kit(pl):
    w = pl + C.seeds(False) + K.asm(*K.p_all(0)) + [K.NOP] + mk458.C84 + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("ye", kit(plant(E_SEED, 0x0A00))), ("yr", kit(plant(R_SEED, 0x0B00))),
            ("ya", kit(plant(A_SEED, 0x0C00))), ("none", kit([]))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out460"))
