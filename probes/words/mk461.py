"""Four-hundred-and-sixty-first round: 00000018 20000001 .. and b4000017 b802a016 ...

With 1600 the route runs 06600019 08088d00 .. and 00000018 20000001 .. and stops at b4000017 b802a016 .. (x17 b4000017 b802a016 c0026081,
no form).  Kit 445's shape (word alone, census.py's _a frame, A / B seeds, p all 0 / 1), with Y
planted first at every e seed so a Y load reads a named value: Y:[e_k] = 0x0A00 + k (A seeds,
e_k = 0x1000 + 0x10k) or 0x0D00 + k (B seeds, e_k = 0x800 + 0x20k).  QQQQ_S_P.  Read 292 bytes.
Wipe first.

    python3 -I mk461.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import census as C  # noqa: E402

WORDS = [
    (0x0000001820000001, [0x00000018, 0x20000001, 0x341E0008, 0xA0110800]),
    (0xB4000017B802A016, [0xB4000017, 0xB802A016, 0xC0026081]),
]


def plant(shift):
    w = []
    for k in range(1, 16):
        a, v = (0x800 + 0x20 * k, 0x0D00 + k) if shift else (0x1000 + 0x10 * k, 0x0A00 + k)
        w += K.asm(*K.load24(9, v)) + K.store(9, a) + [K.NOP]
    return w


def kit(words, shift, p):
    w = plant(shift) + C.seeds(shift) + K.asm(*K.p_all(p)) + [K.NOP] + list(words) + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, s, p), kit(w, s == "B", p)) for q, w in WORDS for s in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out461"))
