"""Four-hundred-and-sixty-third round: 094118d7 4002a001 .. (x17 094118d7 4002a001 d0106000).

With 1601 the route stops here.  Kit 461's shape (word alone, A / B seeds, p all 0 / 1, Y planted
at every e seed: 0x0A00 + k / 0x0D00 + k), plus X planted at every A seed: X:[A_k] = 0x0E0000 + k
(A: A_k = 0x200 + 0x10k; B: A_k = 0x100 + 0x8k).  QQQQ_S_P.  Read 292 bytes.  Wipe first.

    python3 -I mk463.py [OUTDIR]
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

C8F = [0x094118D7, 0x4002A001, 0xD0106000]


def xplants(shift):
    return mk459.plant([((0x100 + 0x8 * k) if shift else (0x200 + 0x10 * k), 0x0E0000 + k) for k in range(1, 16)])


def kit(words, shift, p):
    w = xplants(shift) + mk461.plant(shift) + C.seeds(shift) + K.asm(*K.p_all(p)) + [K.NOP] + list(words) + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("094118d74002a001_%s_%d" % (s, p), kit(C8F, s == "B", p)) for s in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out463"))
